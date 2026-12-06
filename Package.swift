// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LockGuard",
    platforms: [.macOS(.v14)],
    targets: [
        // Menu bar app: the guard, the log window and the alerts.
        .executableTarget(name: "LockGuard"),
    ]
)
