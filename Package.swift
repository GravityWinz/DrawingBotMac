// swift-tools-version: 6.0
import Foundation
import PackageDescription

let archive = ProcessInfo.processInfo.environment["DRAWINGBOT_ENGINE_ARCHIVE"]

let package = Package(
    name: "DrawingBotMac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DrawingBotMac", targets: ["DrawingBotMac"])],
    targets: [
        .systemLibrary(name: "DrawingBotBridge", path: "Engine/Bridge/include"),
        .executableTarget(
            name: "DrawingBotMac",
            dependencies: archive == nil ? [] : ["DrawingBotBridge"],
            swiftSettings: archive == nil ? [] : [.define("DRAWINGBOT_ENGINE")],
            linkerSettings: archive.map { [.unsafeFlags([$0])] } ?? []
        ),
    ]
)
