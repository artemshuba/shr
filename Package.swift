// swift-tools-version: 6.4
import PackageDescription

let atomic: Target.Dependency = .product(name: "AtomicBase", package: "Atomic")
let core: Target.Dependency = .product(name: "SHCore", package: "SHEngine")
let rendering: Target.Dependency = .product(name: "SHRendering", package: "SHEngine")

let package = Package(
    name: "SHR",
    platforms: [.macOS(.v27)],
    products: [
        .executable(name: "SHR", targets: ["SHR"]),
        .library(name: "SH1", targets: ["SH1Assets", "SH1Game", "SH1Rendering"])
    ],
    dependencies: [
        .package(name: "Atomic", path: "../Atomic/main"),
        .package(path: "Packages/SHEngine")
    ],
    targets: [
        .target(name: "SH1Assets", dependencies: [core], path: "Sources/SH1/SH1Assets"),
        .target(name: "SH1Game", dependencies: [core, "SH1Assets"], path: "Sources/SH1/SH1Game"),
        .target(name: "SH1Rendering", dependencies: [core, rendering, "SH1Assets", "SH1Game", atomic],
                path: "Sources/SH1/SH1Rendering", resources: [.copy("Resources/CafeMaterials.png")]),
        .executableTarget(name: "SHR", dependencies: [
            core, rendering, "SH1Assets", "SH1Game", "SH1Rendering", atomic
        ]),
        .testTarget(name: "SH1AssetsTests", dependencies: [core, "SH1Assets"]),
        .testTarget(name: "SH1GameTests", dependencies: [core, "SH1Game", "SH1Assets"]),
        .testTarget(name: "SH1RenderingTests", dependencies: [rendering, "SH1Rendering", "SH1Game", "SH1Assets"])
    ]
)
