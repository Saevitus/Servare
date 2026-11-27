// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ServāreCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ServāreCore", targets: ["ServāreCore"]),
    ],
    targets: [
        .target(
            name: "ServāreCore",
            dependencies: ["RustCoreFFI"],
            path: "Sources/ServareCore"),
        .binaryTarget(name: "RustCoreFFI", path: "RustCoreFFI.xcframework")
    ]
)
