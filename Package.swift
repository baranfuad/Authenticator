// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Authenticator",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Authenticator", targets: ["App"])
    ],
    targets: [
        .executableTarget(
            name: "App",
            dependencies: [],
            path: "Sources/App"
        )
    ]
)