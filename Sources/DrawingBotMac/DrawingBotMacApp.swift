import SwiftUI

@main
struct DrawingBotMacApp: App {
    var body: some Scene {
        WindowGroup {
            SourceInspector()
                .frame(minWidth: 640, minHeight: 400)
        }
        .defaultSize(width: 960, height: 640)
    }
}
