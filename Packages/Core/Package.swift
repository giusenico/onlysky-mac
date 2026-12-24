// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Core",
    // `.v26` needs tools-version 6.2; the string form is accepted by 6.0.
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "OnlySkyCore", targets: ["OnlySkyCore"]),
    ],
    dependencies: [
        .package(path: "../Contract"),
    ],
    targets: [
        .target(
            name: "OnlySkyCore",
            dependencies: [.product(name: "OnlySkyContract", package: "Contract")]
        ),
        .testTarget(
            name: "OnlySkyCoreTests",
            dependencies: ["OnlySkyCore", .product(name: "OnlySkyContract", package: "Contract")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
