// swift-tools-version: 6.0
import Foundation
import PackageDescription

let libraries = [
    (variable: "DRAWINGBOT_ENGINE_ARCHIVE", module: "DrawingBotBridge", define: "DRAWINGBOT_ENGINE"),
    (variable: "DRAWINGBOT_SVG_ARCHIVE", module: "DrawingBotSVG", define: "DRAWINGBOT_SVG"),
    (variable: "DRAWINGBOT_PROJECT_ARCHIVE", module: "DrawingBotProject", define: "DRAWINGBOT_PROJECT"),
]
var dependencies: [Target.Dependency] = []
var swiftSettings: [SwiftSetting] = []
var linkerSettings: [LinkerSetting] = []
for library in libraries {
    if let archive = ProcessInfo.processInfo.environment[library.variable] {
        dependencies.append(.target(name: library.module))
        swiftSettings.append(.define(library.define))
        linkerSettings.append(.unsafeFlags([archive]))
    }
}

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
            dependencies: dependencies,
            swiftSettings: swiftSettings,
            linkerSettings: linkerSettings
        ),
    ]
)
