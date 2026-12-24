// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Contract",
    // `.v26` needs tools-version 6.2; the string form is accepted by 6.0.
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "OnlySkyContract", targets: ["OnlySkyContract"]),
    ],
    targets: [
        .target(name: "OnlySkyContract"),
        .testTarget(name: "OnlySkyContractTests", dependencies: ["OnlySkyContract"]),
    ],
    swiftLanguageModes: [.v5]
)
