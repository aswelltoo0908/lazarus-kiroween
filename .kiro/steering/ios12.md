---
inclusion: fileMatch
fileMatchPattern: "**/*.swift"
---

# iOS 12 compatibility

- Deployment target iOS 12.0. First test device: iPhone 6 on iOS 12.5.7.
- Pure UIKit. `AppDelegate` owns `window`. No `SceneDelegate` and no `UIApplicationSceneManifest` in Info.plist.
- Concurrency: closures and GCD (`DispatchQueue.main.async`). Networking: `URLSession.dataTask(with:completionHandler:)`.
- Images: `UIImagePickerController` for the library and the camera.
- Zero third-party iOS dependencies (no CocoaPods, Carthage, or Swift packages).
- Image upload: JPEG, longest side <= 1280 px, quality 0.6, <= 1.5 MB. Downscale with ImageIO (`CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceThumbnailMaxPixelSize` 1280, `kCGImageSourceCreateThumbnailFromImageAlways`, `kCGImageSourceCreateThumbnailWithTransform`) from the picker's `.imageURL`, so the full bitmap is never decoded. Camera captures have no URL: downscale the returned image once and release it. If the JPEG is still over 1.5 MB, shrink further; never send it oversize.
- Microphone and speech recognition run only in the main app, never in an extension.
- Text uses Dynamic Type (`UIFont.preferredFont(forTextStyle:)`, `adjustsFontForContentSizeCategory = true`). Use explicit colors and bundled images.
- Forbidden iOS 13+ APIs: `SwiftUI`, `Combine`, `async`/`await`, `Task {`, `actor `, `SceneDelegate`, `UIScene`, `UIImage(systemName:`, `UIColor.systemBackground`, `UIColor.label`, `PHPicker`, `VisionKit`, `VNRecognizeTextRequest`, `DiffableDataSource`, `CompositionalLayout`, `UIMenu`, `URLSession.bytes`, `webSocketTask`.
- `./scripts/check-ios12-apis.sh` scans for these on agent saves. `DispatchQueue.main.async`, `UIMenuController`, and properties like `option.label` are allowed. The scanner is a fast first pass; the iOS 12.0 compile on the build host is the authoritative check.
- Track static checks, compilation, signed installation, and on-device tests separately. One does not prove another.
