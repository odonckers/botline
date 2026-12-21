// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BotdMac",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/odonckers/botd-sdk.git", revision: "7c83fe9642790fba83b613ad897805c70b5d6eb5"), .package(path: "../shared/BotlineUI")],
    targets: [.executableTarget(name: "BotdMac", dependencies: [
        .product(name: "BotdClient", package: "botd-sdk"),
        .product(name: "BotlineUI", package: "BotlineUI")
    ], resources: [.copy("Relay")]), .testTarget(name: "BotdMacTests", dependencies: ["BotdMac"])]
)
