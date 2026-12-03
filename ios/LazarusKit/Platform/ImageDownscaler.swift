import CoreGraphics
import Foundation
import ImageIO
import MobileCoreServices
import UIKit

/// Why the Image_Downscaler could not produce an Upload_JPEG.
public enum ImageDownscalerError: Error, Equatable {
    /// The selected image cannot be read or decoded (4.6 → `Copy.photoNotRead`).
    case unreadable
    /// No JPEG of at most `maxBytes` with a longest side of at least `minPixelSize`
    /// could be produced (4.5 → `Copy.photoNotPrepared`).
    case tooLarge
}

/// Produces the Upload_JPEG: longest side at most 1,280 px, quality 0.6, at most 1,500,000 bytes
/// (Requirement 4).
///
/// The asynchronous methods do the work on a private serial background queue and deliver the
/// result on the main queue. The `...Sync` methods do the same work on the calling thread.
/// Nothing here keeps a reference to the picked image after the call finishes.
public final class ImageDownscaler {
    public let maxPixelSize: Int
    public let quality: CGFloat
    public let maxBytes: Int
    public let minPixelSize: Int

    /// Each re-encode round shrinks the longest side to this fraction of the previous one.
    public static let shrinkFactor: CGFloat = 0.8

    private let workQueue = DispatchQueue(label: "app.lazarus.image-downscaler", qos: .userInitiated)

    public init(maxPixelSize: Int = 1280,
                quality: CGFloat = 0.6,
                maxBytes: Int = 1_500_000,
                minPixelSize: Int = 320) {
        self.maxPixelSize = maxPixelSize
        self.quality = quality
        self.maxBytes = maxBytes
        self.minPixelSize = minPixelSize
    }

    // MARK: - Asynchronous API (background work, main-queue delivery)

    /// Picker result with an image file URL (4.1).
    public func makeUploadJPEG(from url: URL,
                               completion: @escaping (Result<Data, ImageDownscalerError>) -> Void) {
        workQueue.async {
            let result = self.makeUploadJPEGSync(from: url)
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    /// Picker result without a file URL, such as a camera capture (4.2).
    ///
    /// The full-size image is redrawn once, then this method drops its reference before
    /// encoding. The caller should not keep its own reference either.
    public func makeUploadJPEG(from image: UIImage,
                               completion: @escaping (Result<Data, ImageDownscalerError>) -> Void) {
        var fullSize: UIImage? = image
        workQueue.async {
            let base: CGImage? = autoreleasepool { () -> CGImage? in
                let redrawn = fullSize.flatMap { self.redrawUpright($0) }
                fullSize = nil
                return redrawn
            }
            let result: Result<Data, ImageDownscalerError>
            if let base = base {
                result = self.encodeWithinLimit(base, resize: { image, longestSide in
                    self.redraw(image, longestSide: longestSide)
                })
            } else {
                result = .failure(.unreadable)
            }
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    // MARK: - Synchronous core

    /// Creates the Upload_JPEG from an image file with an ImageIO thumbnail, so the full-size
    /// bitmap is never decoded. Later shrink rounds re-thumbnail from the same source.
    public func makeUploadJPEGSync(from url: URL) -> Result<Data, ImageDownscalerError> {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions),
              CGImageSourceGetCount(source) > 0 else {
            return .failure(.unreadable)
        }
        let first: CGImage? = autoreleasepool { () -> CGImage? in
            thumbnail(from: source, longestSide: maxPixelSize)
        }
        guard let base = first else {
            return .failure(.unreadable)
        }
        return encodeWithinLimit(base, resize: { _, longestSide in
            self.thumbnail(from: source, longestSide: longestSide)
        })
    }

    /// Creates the Upload_JPEG from an in-memory image with one upright redraw.
    public func makeUploadJPEGSync(from image: UIImage) -> Result<Data, ImageDownscalerError> {
        let first: CGImage? = autoreleasepool { () -> CGImage? in
            redrawUpright(image)
        }
        guard let base = first else {
            return .failure(.unreadable)
        }
        return encodeWithinLimit(base, resize: { current, longestSide in
            self.redraw(current, longestSide: longestSide)
        })
    }

    /// The longest side for the next shrink round, or `nil` when the floor is already reached.
    /// Never returns less than `minPixelSize`, so the floor size itself is tried once.
    public static func nextLongestSide(after longestSide: Int, minPixelSize: Int) -> Int? {
        guard longestSide > minPixelSize else { return nil }
        let shrunk = Int((CGFloat(longestSide) * shrinkFactor).rounded(.down))
        return max(shrunk, minPixelSize)
    }

    // MARK: - Encode loop (4.3, 4.4, 4.5)

    /// Encodes at `quality`; while the JPEG exceeds `maxBytes`, shrinks with `resize` and
    /// re-encodes. Fails with `.tooLarge` when the longest side cannot go lower.
    private func encodeWithinLimit(_ base: CGImage,
                                   resize: (CGImage, Int) -> CGImage?) -> Result<Data, ImageDownscalerError> {
        var current = base
        while true {
            let step: (data: Data?, next: CGImage?) = autoreleasepool {
                () -> (data: Data?, next: CGImage?) in
                guard let jpeg = encodeJPEG(current) else {
                    return (nil, nil)
                }
                if jpeg.count <= maxBytes {
                    return (jpeg, nil)
                }
                let longest = max(current.width, current.height)
                guard let nextSide = ImageDownscaler.nextLongestSide(after: longest,
                                                                     minPixelSize: minPixelSize),
                      let smaller = resize(current, nextSide),
                      max(smaller.width, smaller.height) < longest else {
                    return (nil, nil)
                }
                return (nil, smaller)
            }
            if let data = step.data {
                return .success(data)
            }
            guard let next = step.next else {
                return .failure(.tooLarge)
            }
            current = next
        }
    }

    private func encodeJPEG(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData,
                                                                 kUTTypeJPEG, 1, nil) else {
            return nil
        }
        let properties = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return output as Data
    }

    // MARK: - Resizing

    /// ImageIO thumbnail with the orientation transform applied (upright pixels).
    private func thumbnail(from source: CGImageSource, longestSide: Int) -> CGImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            return nil
        }
        // ImageIO does not upscale; this only guards against a thumbnail above the limit.
        if max(image.width, image.height) > longestSide {
            return redraw(image, longestSide: longestSide)
        }
        return image
    }

    /// Redraws a `UIImage` once at scale 1 (pixels), honoring `imageOrientation`, with the
    /// longest side capped at `maxPixelSize`.
    private func redrawUpright(_ image: UIImage) -> CGImage? {
        guard image.cgImage != nil || image.ciImage != nil else { return nil }
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        guard pixelWidth >= 1, pixelHeight >= 1 else { return nil }
        let size = ImageDownscaler.fittedSize(width: pixelWidth, height: pixelHeight,
                                              longestSide: min(CGFloat(maxPixelSize),
                                                               max(pixelWidth, pixelHeight)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let rendered = renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.cgImage
    }

    /// Redraws an upright `CGImage` so its longest side is `longestSide` pixels.
    private func redraw(_ image: CGImage, longestSide: Int) -> CGImage? {
        let size = ImageDownscaler.fittedSize(width: CGFloat(image.width),
                                              height: CGFloat(image.height),
                                              longestSide: CGFloat(longestSide))
        let width = Int(size.width)
        let height = Int(size.height)
        guard let context = CGContext(data: nil,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Integral pixel size with the aspect ratio kept and the longest side equal to `longestSide`.
    private static func fittedSize(width: CGFloat, height: CGFloat, longestSide: CGFloat) -> CGSize {
        let scale = longestSide / max(width, height)
        return CGSize(width: max(1, (width * scale).rounded()),
                      height: max(1, (height * scale).rounded()))
    }
}
