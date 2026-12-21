// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BotlineUI", platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "BotlineUI", targets: ["BotlineUI"])],
    targets: [.target(name: "BotlineUI"), .testTarget(name: "BotlineUITests", dependencies: ["BotlineUI"])]
)
