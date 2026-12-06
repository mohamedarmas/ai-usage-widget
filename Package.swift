// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AIUsageWidget",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AIUsageWidget", path: "Sources/AIUsageWidget"),
        .executableTarget(name: "claude-bridge", path: "Sources/claude-bridge"),
    ]
)
