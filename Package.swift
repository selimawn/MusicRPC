// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MusicRPC",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "MusicRPC",
            path: "Sources/MusicRPC"
        )
    ]
)