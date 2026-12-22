// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "SHR",
    platforms: [.macOS(.v27)],
    products: [.executable(name: "SHR", targets: ["SHR"])],
    dependencies: [.package(name: "Atomic", path: "../../main")],
    targets: [
        .target(name: "DiscKit"),
        .target(name: "SHRGame", dependencies: ["DiscKit"]),
        .target(name: "SHRRendering", dependencies: [
            "DiscKit", "SHRGame", .product(name: "AtomicBase", package: "Atomic")
        ]),
        .executableTarget(name: "SHR", dependencies: ["DiscKit", "SHRGame", "SHRRendering"]),
        .testTarget(name: "DiscKitTests", dependencies: ["DiscKit"]),
        .testTarget(name: "SHRGameTests", dependencies: ["SHRGame", "DiscKit"])
    ]
)
