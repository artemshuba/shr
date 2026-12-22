// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "SilentHillViewer",
    platforms: [.macOS(.v27)],
    products: [.executable(name: "SilentHillViewer", targets: ["Viewer"])],
    dependencies: [.package(name: "Atomic", path: "../../main")],
    targets: [
        .target(name: "DiscKit"),
        .executableTarget(name: "Viewer", dependencies: [
            "DiscKit", .product(name: "AtomicBase", package: "Atomic")
        ]),
        .testTarget(name: "DiscKitTests", dependencies: ["DiscKit"])
    ]
)
