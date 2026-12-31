// swift-tools-version: 6.4
import PackageDescription

/// The engine, at the revision that the game is tested with. The game names the same one. Set `ATOMIC_PATH` to the
/// absolute path of a checkout to build with that instead.
let atomicPackage: Package.Dependency =
    Context.environment["ATOMIC_PATH"].map { .package(name: "Atomic", path: $0) }
    ?? .package(
        url: "https://github.com/artemshuba/Atomic.git", revision: "9879a20109ab28a1bc3a1f6929e0d34d093f34e6")

/// Code that runs for every frame. Debug builds optimise it too, or the game would not reach the display's rate.
let everyFrame: [SwiftSetting] = [.unsafeFlags(["-O"], .when(configuration: .debug))]

let package = Package(
    name: "SHEngine",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "SHCore", targets: ["SHCore"]),
        .library(name: "SHInput", targets: ["SHInput"]),
        .library(name: "SHRendering", targets: ["SHRendering"])
    ],
    dependencies: [atomicPackage],
    targets: [
        .target(name: "SHCore", swiftSettings: everyFrame),
        .target(name: "SHInput", dependencies: ["SHCore"]),
        .target(name: "SHRendering", dependencies: [
            "SHCore", .product(name: "AtomicBase", package: "Atomic"),
            .product(name: "AtomicAnimation", package: "Atomic"),
            .product(name: "AtomicAnimationCore", package: "Atomic")
        ], resources: [.copy("Shaders")], swiftSettings: everyFrame),
        .testTarget(name: "SHCoreTests", dependencies: ["SHCore"]),
        .testTarget(name: "SHInputTests", dependencies: ["SHCore", "SHInput"]),
        .testTarget(name: "SHRenderingTests", dependencies: [
            "SHCore", "SHRendering", .product(name: "AtomicBase", package: "Atomic")
        ])
    ]
)
