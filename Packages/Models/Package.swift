// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Models",
    // `.v26` needs tools-version 6.2; the string form is accepted by 6.0.
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "OnlySkyModels", targets: ["OnlySkyModels"]),
    ],
    dependencies: [
        .package(path: "../Contract"),
    ],
    targets: [
        .target(
            name: "OnlySkyModels",
            dependencies: [.product(name: "OnlySkyContract", package: "Contract")]
        ),
        .testTarget(
            name: "OnlySkyModelsTests",
            dependencies: ["OnlySkyModels", .product(name: "OnlySkyContract", package: "Contract")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
