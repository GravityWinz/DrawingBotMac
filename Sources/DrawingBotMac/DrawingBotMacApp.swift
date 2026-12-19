import SwiftUI
import UniformTypeIdentifiers

@main
struct DrawingBotMacApp: App {
    var body: some Scene {
        WindowGroup {
            Workspace()
                .frame(minWidth: 680, minHeight: 450)
        }
        .defaultSize(width: 960, height: 640)
    }
}

private struct Workspace: View {
    private enum Tab {
        case source, preview
    }

    @ViewState private var tab = Tab.source
    @StateObject private var generation = GenerationController()

    var body: some View {
        TabView(selection: $tab) {
            SourceInspector(isActive: tab == .source, generation: generation)
                .tabItem { Label("Source Image", systemImage: "photo") }
                .tag(Tab.source)
            PreviewWindow(isActive: tab == .preview)
                .tabItem { Label("Drawing Preview", systemImage: "scribble") }
                .tag(Tab.preview)
        }
        .onDisappear { generation.close() }
    }
}

private struct PreviewWindow: View {
    private enum Selection {
        case fixture
        case overlay

        var allowedTypes: [UTType] {
            switch self {
            case .fixture: [.json]
            case .overlay: [.jpeg, .png]
            }
        }
    }

    let isActive: Bool

    @ViewState private var drawing: StrokePreview?
    @ViewState private var sourceImage: CGImage?
    @ViewState private var showSource = true
    @ViewState private var selection = Selection.fixture
    @ViewState private var choosingFile = false
    @ViewState private var work: Task<Void, Never>?
    @ViewState private var loading = false
    @ViewState private var failure: String?
    @ViewState private var magnification = 1.0
    @ViewState private var viewportID = UUID()

    var body: some View {
        VStack(spacing: 0) {
            if let drawing {
                StrokeSurface(
                    drawing: drawing,
                    sourceImage: showSource ? sourceImage : nil,
                    magnification: $magnification
                )
                .id(viewportID)
            } else {
                ContentUnavailableView(
                    "Open a drawing fixture",
                    systemImage: "scribble",
                    description: Text("Choose a .geometry.json file from a reference benchmark.")
                )
            }
            if let drawing {
                let paper = drawing.fixture.paper
                HStack {
                    Text("\(drawing.fixture.strokes.count.formatted()) strokes")
                    Text("\(drawing.fixture.segmentCount.formatted()) segments")
                    Spacer()
                    Text("\(paper.width.formatted()) × \(paper.height.formatted()) mm")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
        .overlay {
            if loading {
                ProgressView()
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Loading drawing fixture")
            }
        }
        .toolbar {
            if isActive {
                Button("Open Drawing", systemImage: "folder") { choose(.fixture) }
                    .keyboardShortcut("o")
                    .disabled(loading)
                Button("Add Source Overlay", systemImage: "photo") { choose(.overlay) }
                    .disabled(drawing == nil || loading)
                    .help(drawing.map { "Select " + URL(filePath: $0.fixture.source).lastPathComponent } ?? "Add Source Overlay")
                Toggle("Show Source", systemImage: "eye", isOn: $showSource)
                    .disabled(sourceImage == nil)
                Button("Zoom Out", systemImage: "minus.magnifyingglass") {
                    magnification = max(0.25, magnification / 1.25)
                }
                .disabled(drawing == nil)
                Button("Zoom In", systemImage: "plus.magnifyingglass") {
                    magnification = min(8, magnification * 1.25)
                }
                .disabled(drawing == nil)
                Button("Fit to Page", systemImage: "arrow.up.left.and.arrow.down.right", action: fit)
                    .keyboardShortcut("0")
                    .disabled(drawing == nil)
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: selection.allowedTypes, onCompletion: opened)
        .alert("Unable to Open File", isPresented: Binding(
            get: { failure != nil },
            set: { if !$0 { failure = nil } }
        )) {} message: {
            Text(failure ?? "")
        }
        .onDisappear {
            work?.cancel()
            loading = false
        }
    }

    private func choose(_ selection: Selection) {
        self.selection = selection
        choosingFile = true
    }

    private func fit() {
        viewportID = UUID()
        magnification = 1
    }

    private func opened(_ result: Result<URL, Error>) {
        let url: URL
        switch result {
        case .success(let file): url = file
        case .failure(let error):
            failure = error.localizedDescription
            return
        }

        work?.cancel()
        loading = true
        let selection = selection
        let fixture = drawing?.fixture
        work = Task {
            do {
                switch selection {
                case .fixture:
                    let preview = try await runInBackground {
                        let accessing = url.startAccessingSecurityScopedResource()
                        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                        return try StrokePreview(fixture: PreviewFixture.load(geometryURL: url))
                    }
                    try Task.checkCancellation()
                    drawing = preview
                    sourceImage = nil
                    fit()
                case .overlay:
                    guard let fixture else {
                        loading = false
                        return
                    }
                    let image = try await runInBackground {
                        let accessing = url.startAccessingSecurityScopedResource()
                        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                        return try fixture.loadOverlay(from: url)
                    }
                    try Task.checkCancellation()
                    sourceImage = image
                    showSource = true
                }
                loading = false
            } catch {
                if !Task.isCancelled {
                    failure = error.localizedDescription
                    loading = false
                }
            }
        }
    }

    private func runInBackground<T: Sendable>(_ action: @escaping @Sendable () throws -> T) async throws -> T {
        let task = Task.detached(priority: .userInitiated) { try action() }
        return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
    }
}
