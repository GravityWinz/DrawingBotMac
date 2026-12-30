import AppKit
import os
import QuartzCore
import SwiftUI

// Standalone release harness for the same StrokeSurface used by the app.
@main
@MainActor
final class PreviewBenchmark: NSObject, NSApplicationDelegate, ObservableObject {
    @Published private var elapsed = 0.0
    @Published private var drawing: StrokePreview?
    private var window: NSWindow?
    private var replayStart: CFTimeInterval?
    private var replayCompletion: CheckedContinuation<Void, Never>?
    private let signposter = OSSignposter(subsystem: "DrawingBotMac", category: "Navigation")

    static func main() {
        let harness = PreviewBenchmark()
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        application.delegate = harness
        application.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard CommandLine.arguments.count == 2 else {
            fatalError("Usage: measure-preview /path/to/fixture.geometry.json")
        }
        if ProcessInfo.processInfo.environment["DRAWINGBOT_TEMPORARY_60HZ"] == "1" {
            configureBenchmarkDisplay()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.openWindow() }
        } else {
            openWindow()
        }
    }

    private func configureBenchmarkDisplay() {
        let id = CGMainDisplayID()
        guard let current = CGDisplayCopyDisplayMode(id), current.refreshRate != 60 else { return }
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = CGDisplayCopyAllDisplayModes(id, options) as NSArray? ?? []
        guard let mode = modes.map({ $0 as! CGDisplayMode }).first(where: {
            $0.width == current.width && $0.height == current.height &&
            $0.pixelWidth == current.pixelWidth && $0.pixelHeight == current.pixelHeight &&
            $0.refreshRate == 60
        }) else { fatalError("No 60 Hz mode matched the current display resolution.") }
        // Core Graphics restores the prior mode when the benchmark process exits.
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success else {
            fatalError("Could not begin temporary display configuration.")
        }
        guard CGConfigureDisplayWithDisplayMode(configuration, id, mode, nil) == .success else {
            CGCancelDisplayConfiguration(configuration)
            fatalError("Could not select a temporary 60 Hz mode.")
        }
        let status = CGCompleteDisplayConfiguration(configuration, .forAppOnly)
        guard status == .success else {
            fatalError("Could not apply the temporary 60 Hz mode (Core Graphics error \(status.rawValue)).")
        }
    }

    private func openWindow() {
        guard let screen = NSScreen.screens.first(where: {
            $0.maximumFramesPerSecond == 60 && $0.visibleFrame.width >= 1440 && $0.visibleFrame.height >= 900
        }) else { fatalError("A 60 Hz display with space for a 1440 × 900 viewport is required.") }
        let frame = CGRect(x: screen.visibleFrame.midX - 720, y: screen.visibleFrame.midY - 450,
                           width: 1440, height: 900)
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered,
                              defer: false, screen: screen)
        window.title = "DrawingBotMac Preview Benchmark"
        let host = NSHostingController(rootView: Content(benchmark: self))
        host.sizingOptions = []
        window.contentViewController = host
        window.setFrame(window.frameRect(forContentRect: frame), display: false)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        self.window = window
        let url = URL(filePath: CommandLine.arguments[1])
        Task {
            do {
                try await run(fixtureURL: url)
                NSApp.terminate(nil)
            } catch {
                fatalError(error.localizedDescription)
            }
        }
    }

    private func run(fixtureURL: URL) async throws {
        try await Task.sleep(for: .seconds(2))
        guard let window else { fatalError("Benchmark window was not created") }
        let viewport = window.contentView?.bounds.size ?? .zero
        let screen = window.screen
        print("viewport=\(viewport.width)x\(viewport.height) visible=\(window.isVisible) frame=\(window.frame)")
        print("display=\(screen?.localizedName ?? "none") refresh_hz=\(screen?.maximumFramesPerSecond ?? 0)")
        fflush(nil)
        guard window.isVisible, viewport == CGSize(width: 1440, height: 900), screen?.maximumFramesPerSecond == 60 else {
            fatalError("The window was not visible at 1440 × 900 on a 60 Hz screen.")
        }
        reportFootprint("idle")
        drawing = try await Task.detached {
            try StrokePreview(fixture: PreviewFixture.load(geometryURL: fixtureURL))
        }.value
        try await Task.sleep(for: .seconds(3))
        let runCount = ProcessInfo.processInfo.environment["DRAWINGBOT_PREVIEW_RUNS"] ?? "5"
        guard let lastRun = Int(runCount), (1...5).contains(lastRun) else {
            fatalError("Use 1–5 measured runs.")
        }
        for run in 0...lastRun {
            let interval = signposter.beginInterval("Preview Navigation", id: signposter.makeSignpostID(),
                                                   "run=\(run)")
            guard let screen else { fatalError("No benchmark display") }
            // Drive the same continuous gesture path from display timing.
            await withCheckedContinuation { continuation in
                replayCompletion = continuation
                replayStart = nil
                let link = screen.displayLink(target: self, selector: #selector(advanceNavigation(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
                link.add(to: .main, forMode: .common)
            }
            signposter.endInterval("Preview Navigation", interval)
            reportFootprint("run\(run)")
            elapsed = 0
            try await Task.sleep(for: .seconds(1))
        }
    }

    @objc private func advanceNavigation(_ link: CADisplayLink) {
        if replayStart == nil { replayStart = link.targetTimestamp }
        guard let replayStart else { return }
        let t = link.targetTimestamp - replayStart
        if t >= 20 {
            link.invalidate()
            replayCompletion?.resume()
            replayCompletion = nil
            return
        }
        elapsed = t
    }

    private func reportFootprint(_ phase: String) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            print("\(phase) footprint_bytes=\(info.phys_footprint) peak_bytes=\(info.ledger_phys_footprint_peak)")
            fflush(nil)
        }
    }

    private struct Content: View {
        @ObservedObject var benchmark: PreviewBenchmark

        var body: some View {
            if let drawing = benchmark.drawing {
                let t = benchmark.elapsed
                let zoom = t < 5 ? 1 : t < 10 ? 1 + (t - 5) * 0.6 : t < 15 ? 4 : 4 - (t - 15) * 0.6
                let pan = t < 5 ? t * 48 : t < 10 ? (10 - t) * 48 : t < 15 ? (t - 10) * 180 : (20 - t) * 180
                StrokeSurface(drawing: drawing, sourceImage: nil, magnification: .constant(zoom),
                              replayPan: CGSize(width: pan, height: pan / 2))
            } else {
                Color(nsColor: .windowBackgroundColor)
            }
        }
    }
}
