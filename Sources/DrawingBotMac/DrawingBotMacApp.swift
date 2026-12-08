import SwiftUI

@main
struct DrawingBotMacApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading, spacing: 16) {
                Text("DrawingBotMac")
                    .font(.largeTitle)
                Text("Native drawing studio prototype")
                    .font(.title2)
                Text("First milestone: connect the Rust engine, display representative strokes, and verify cancellation, export, and save/reopen.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(40)
            .frame(minWidth: 640, minHeight: 400)
        }
        .defaultSize(width: 960, height: 640)
    }
}
