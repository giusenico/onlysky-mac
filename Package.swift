// swift-tools-version: 6.0
import PackageDescription

let modules: [Target.Dependency] = [
    .product(name: "OnlySkyContract", package: "Contract"),
    .product(name: "OnlySkyCore", package: "Core"),
    .product(name: "OnlySkyModels", package: "Models"),
    .product(name: "OnlySkyPlatform", package: "Platform"),
    .product(name: "OnlySkySpeech", package: "Speech"),
]

let package = Package(
    name: "OnlySky",
    // `.v26` needs tools-version 6.2; the string form is accepted by 6.0.
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "OnlySkyKit", targets: ["OnlySkyKit"]),
        .executable(name: "onlysky", targets: ["onlysky"]),
        .executable(name: "OnlySkyApp", targets: ["OnlySkyApp"]),
    ],
    dependencies: [
        .package(path: "Packages/Contract"),
        .package(path: "Packages/Core"),
        .package(path: "Packages/Models"),
        .package(path: "Packages/Platform"),
        .package(path: "Packages/Speech"),
    ],
    targets: [
        .target(name: "OnlySkyKit", dependencies: modules),
        .executableTarget(name: "onlysky", dependencies: ["OnlySkyKit"] + modules),
        // The menu-bar app: AppKit/SwiftUI shell over OnlySkyAppCore (view models and pure logic, tested).
        .target(name: "OnlySkyAppCore", dependencies: ["OnlySkyKit"] + modules),
        .executableTarget(name: "OnlySkyApp", dependencies: ["OnlySkyAppCore", "OnlySkyKit"] + modules),
        .testTarget(name: "OnlySkyKitTests", dependencies: ["OnlySkyKit", "OnlySkyAppCore"] + modules),
        .testTarget(name: "OnlySkyAppCoreTests", dependencies: ["OnlySkyAppCore", "OnlySkyKit"] + modules),
    ],
    swiftLanguageModes: [.v5]
)
