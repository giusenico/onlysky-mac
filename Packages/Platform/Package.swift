// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Platform",
    // `.v26` needs tools-version 6.2; the string form is accepted by 6.0.
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "OnlySkyPlatform", targets: ["OnlySkyPlatform"]),
    ],
    dependencies: [
        .package(path: "../Contract"),
    ],
    targets: [
        .target(
            name: "OnlySkyPlatform",
            dependencies: [.product(name: "OnlySkyContract", package: "Contract")]
        ),
        .testTarget(
            name: "OnlySkyPlatformTests",
            dependencies: ["OnlySkyPlatform", .product(name: "OnlySkyContract", package: "Contract")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
