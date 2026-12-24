// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Speech",
    // `.v26` needs tools-version 6.2; the string form is accepted by 6.0.
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "OnlySkySpeech", targets: ["OnlySkySpeech"]),
    ],
    dependencies: [
        .package(path: "../Contract"),
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7"),
    ],
    targets: [
        .target(
            name: "OnlySkySpeech",
            dependencies: [
                .product(name: "OnlySkyContract", package: "Contract"),
                .product(name: "FluidAudio", package: "FluidAudio"),
            ]
        ),
        .testTarget(
            name: "OnlySkySpeechTests",
            dependencies: [
                "OnlySkySpeech", .product(name: "OnlySkyContract", package: "Contract"),
                .product(name: "FluidAudio", package: "FluidAudio"),
            ]
        ),
    ],
    swiftLanguageModes: [.v5]
)
