// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "SHEngine",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "SHCore", targets: ["SHCore"]),
        .library(name: "SHInput", targets: ["SHInput"]),
        .library(name: "SHRendering", targets: ["SHRendering"])
    ],
    dependencies: [.package(name: "Atomic", path: "../../../Atomic/main")],
    targets: [
        .target(name: "SHCore"),
        .target(name: "SHInput", dependencies: ["SHCore"]),
        .target(name: "SHRendering", dependencies: [
            "SHCore", .product(name: "AtomicBase", package: "Atomic"),
            .product(name: "AtomicAnimation", package: "Atomic"),
            .product(name: "AtomicAnimationCore", package: "Atomic")
        ], resources: [.copy("Shaders")]),
        .testTarget(name: "SHCoreTests", dependencies: ["SHCore"]),
        .testTarget(name: "SHInputTests", dependencies: ["SHCore", "SHInput"]),
        .testTarget(name: "SHRenderingTests", dependencies: [
            "SHCore", "SHRendering", .product(name: "AtomicBase", package: "Atomic")
        ])
    ]
)
