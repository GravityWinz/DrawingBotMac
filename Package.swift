// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DrawingBotMac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DrawingBotMac", targets: ["DrawingBotMac"])],
    targets: [.executableTarget(name: "DrawingBotMac")]
)
