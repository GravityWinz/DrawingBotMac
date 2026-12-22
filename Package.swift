// swift-tools-version: 6.0
import Foundation
import PackageDescription

let archive = ProcessInfo.processInfo.environment["DRAWINGBOT_ENGINE_ARCHIVE"]
let svgArchive = ProcessInfo.processInfo.environment["DRAWINGBOT_SVG_ARCHIVE"]
let projectArchive = ProcessInfo.processInfo.environment["DRAWINGBOT_PROJECT_ARCHIVE"]

let package = Package(
    name: "DrawingBotMac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DrawingBotMac", targets: ["DrawingBotMac"])],
    targets: [
        .systemLibrary(name: "DrawingBotBridge", path: "Engine/Bridge/include"),
        .systemLibrary(name: "DrawingBotSVG", path: "Engine/SVG/include"),
        .systemLibrary(name: "DrawingBotProject", path: "Engine/Project/include"),
        .executableTarget(
            name: "DrawingBotMac",
            dependencies: (archive == nil ? [] : ["DrawingBotBridge"]) + (svgArchive == nil ? [] : ["DrawingBotSVG"]) + (projectArchive == nil ? [] : ["DrawingBotProject"]),
            swiftSettings: (archive == nil ? [] : [.define("DRAWINGBOT_ENGINE")]) + (svgArchive == nil ? [] : [.define("DRAWINGBOT_SVG")]) + (projectArchive == nil ? [] : [.define("DRAWINGBOT_PROJECT")]),
            linkerSettings: [archive, svgArchive, projectArchive].compactMap { $0 }.map { .unsafeFlags([$0]) }
        ),
    ]
)
