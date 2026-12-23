// swift-tools-version: 6.4
import PackageDescription

let atomic: Target.Dependency = .product(name: "AtomicBase", package: "Atomic")
let core: Target.Dependency = .product(name: "SHCore", package: "SHEngine")
let input: Target.Dependency = .product(name: "SHInput", package: "SHEngine")
let rendering: Target.Dependency = .product(name: "SHRendering", package: "SHEngine")

let package = Package(
    name: "SHR",
    platforms: [.macOS(.v27)],
    products: [
        .executable(name: "SHR", targets: ["SHR"]),
        .library(name: "SH1", targets: ["SH1Assets", "SH1Game", "SH1Rendering", "Mods"]),
        .library(name: "SH1TestSupport", targets: ["SH1TestSupport"])
    ],
    dependencies: [
        .package(name: "Atomic", path: "../Atomic/main"),
        .package(path: "Packages/SHEngine")
    ],
    targets: [
        .target(name: "SH1Assets", dependencies: [core], path: "Sources/SH1/SH1Assets"),
        .target(name: "SH1Game", dependencies: [core, "SH1Assets"], path: "Sources/SH1/SH1Game"),
        .target(name: "SH1Rendering", dependencies: [core, rendering, "SH1Assets", "SH1Game", atomic],
                path: "Sources/SH1/SH1Rendering", resources: [
                    .copy("Resources/CafeMaterials.png"), .copy("Resources/Shaders")
                ]),
        .target(name: "Mods", dependencies: [
            core, rendering, "SH1Assets", "SH1Game", "SH1Rendering", atomic
        ], resources: [
            .copy("StreetAsphalt/AsphaltDetail.metal"), .copy("StreetAsphalt/Materials"),
            .copy("OvercastSky/StreetAir.metal"), .copy("StreetLitter/StreetSilt.metal"),
            .copy("SurfaceImpacts/Impact.metal")
        ]),
        .executableTarget(name: "SHR", dependencies: [
            core, input, rendering, "SH1Assets", "SH1Game", "SH1Rendering", "Mods", atomic
        ]),
        .target(name: "SH1TestSupport", dependencies: [core, "SH1Assets"], path: "Tests/SH1TestSupport"),
        .testTarget(name: "SH1AssetsTests", dependencies: [core, "SH1Assets", "SH1TestSupport"]),
        .testTarget(name: "SH1GameTests", dependencies: [core, "SH1Game", "SH1Assets", "SH1TestSupport"]),
        .testTarget(name: "SH1RenderingTests", dependencies: [
            rendering, "SH1Rendering", "SH1Game", "SH1Assets", "SH1TestSupport"
        ]),
        .testTarget(name: "ModsTests", dependencies: [
            core, rendering, "Mods", "SH1Rendering", "SH1Game", "SH1Assets", "SH1TestSupport"
        ]),
        .testTarget(name: "SHRTests", dependencies: [core, "SHR", "SH1Game", "SH1TestSupport"])
    ]
)
