// swift-tools-version: 6.4
import PackageDescription

/// The engine, at the revision that the game is tested with. SHEngine names the same one. Set `ATOMIC_PATH` to the
/// absolute path of a checkout to build with that instead.
let atomicPackage: Package.Dependency =
    Context.environment["ATOMIC_PATH"].map { .package(name: "Atomic", path: $0) }
    ?? .package(
        url: "https://github.com/artemshuba/Atomic.git", revision: "9879a20109ab28a1bc3a1f6929e0d34d093f34e6")

let atomic: Target.Dependency = .product(name: "AtomicBase", package: "Atomic")
let sound: Target.Dependency = .product(name: "AtomicSound", package: "Atomic")
let wind: Target.Dependency = .product(name: "AtomicEnvironment", package: "Atomic")
let core: Target.Dependency = .product(name: "SHCore", package: "SHEngine")
let input: Target.Dependency = .product(name: "SHInput", package: "SHEngine")
let rendering: Target.Dependency = .product(name: "SHRendering", package: "SHEngine")

/// Code that runs for every frame or decodes the disc. Debug builds optimise it too, or the game would not reach the
/// display's rate and a map would take seconds to load.
let everyFrame: [SwiftSetting] = [.unsafeFlags(["-O"], .when(configuration: .debug))]

let package = Package(
    name: "SHR",
    platforms: [.macOS(.v27)],
    products: [
        .executable(name: "SHR", targets: ["SHR"]),
        .library(name: "SH1", targets: ["SH1Assets", "SH1Game", "SH1Rendering", "Mods"]),
        .library(name: "SH1TestSupport", targets: ["SH1TestSupport"])
    ],
    dependencies: [
        atomicPackage,
        .package(path: "Packages/SHEngine")
    ],
    targets: [
        .target(name: "SH1Assets", dependencies: [core], path: "Sources/SH1/SH1Assets", swiftSettings: everyFrame),
        .target(name: "SH1Game", dependencies: [core, "SH1Assets"], path: "Sources/SH1/SH1Game",
                swiftSettings: everyFrame),
        .target(name: "SH1Rendering", dependencies: [core, rendering, "SH1Assets", "SH1Game", atomic],
                path: "Sources/SH1/SH1Rendering", resources: [.copy("Resources/Shaders")], swiftSettings: everyFrame),
        .target(name: "Mods", dependencies: [
            core, rendering, "SH1Assets", "SH1Game", "SH1Rendering", atomic, wind
        ], path: "Mods", exclude: [
            "README.md", "HDTextures/README.md", "HDTextures/MATERIALS.md", "HDTextures/Tools"
        ], resources: [
            .copy("HDTextures/AsphaltDetail.metal"), .copy("HDTextures/HDDetail.metal"),
            .copy("HDTextures/Materials"),
            .copy("OvercastSky/StreetAir.metal"), .copy("LeavesAndLitter/StreetSilt.metal"),
            .copy("Litter/Litter.metal"), .copy("BulletImpacts/Impact.metal"),
            .copy("MuzzleFlashAndSmoke/Gunfire.metal"), .copy("BloodSpray/Blood.metal")
        ], swiftSettings: everyFrame),
        .executableTarget(name: "SHR", dependencies: [
            core, input, rendering, "SH1Assets", "SH1Game", "SH1Rendering", "Mods", atomic, sound
        ]),
        .target(name: "SH1TestSupport", dependencies: [core, "SH1Assets"], path: "Tests/SH1TestSupport"),
        .testTarget(name: "SH1AssetsTests", dependencies: [core, "SH1Assets", "SH1TestSupport"]),
        .testTarget(
            name: "SH1GameTests", dependencies: [core, "SH1Game", "SH1Assets", "SH1TestSupport"],
            exclude: ["Route"]),
        .testTarget(name: "SH1RenderingTests", dependencies: [
            rendering, "SH1Rendering", "SH1Game", "SH1Assets", "SH1TestSupport"
        ]),
        .testTarget(name: "ModsTests", dependencies: [
            core, rendering, wind, atomic, "Mods", "SH1Rendering", "SH1Game", "SH1Assets", "SH1TestSupport"
        ]),
        .testTarget(name: "SHRTests", dependencies: [core, "SHR", "SH1Game", "SH1TestSupport", sound])
    ]
)
