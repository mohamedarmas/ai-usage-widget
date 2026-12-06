// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Meterly",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Meterly", path: "Sources/Meterly"),
        .executableTarget(name: "claude-bridge", path: "Sources/claude-bridge"),
    ]
)
