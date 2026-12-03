// swift-tools-version:5.10
// Kit_Package: compiles the Foundation-only LazarusKit sources and their tests on macOS.
// `Platform/` (UIKit, ImageIO, Security) sits outside `Sources/` and is never part of this package.
import PackageDescription

let package = Package(
    name: "LazarusKit",
    platforms: [.macOS(.v12)],
    products: [
        .library(name: "LazarusKit", targets: ["LazarusKit"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "LazarusKit",
            path: "Sources/LazarusKit"
        ),
        .testTarget(
            name: "LazarusKitTests",
            dependencies: ["LazarusKit"],
            path: "Tests/LazarusKitTests"
        )
    ],
    swiftLanguageVersions: [.v5]
)
