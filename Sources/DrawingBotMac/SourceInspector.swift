import SwiftUI
import UniformTypeIdentifiers

// The property wrapper works with Command Line Tools that omit SwiftUI macros.
private typealias InspectorState<Value> = SwiftUI.State<Value>

struct SourceInspector: View {
    let isActive: Bool
    @ObservedObject var generation: GenerationController

    @InspectorState private var source: DrawingSource?
    @InspectorState private var choosingSource = false
    @InspectorState private var importTask: Task<Void, Never>?
    @InspectorState private var loading = false
    @InspectorState private var importError: String?
    @InspectorState private var settings = Dictionary(uniqueKeysWithValues:
        SketchLinesConfiguration.Setting.allCases.map { ($0, String($0.initial)) }
    )
    @InspectorState private var width = "210"
    @InspectorState private var height = "297"
    @InspectorState private var margin = "10"
    @InspectorState private var penWidth = "0.35"
    @InspectorState private var exporting = false
    @InspectorState private var exportError: String?
    @InspectorState private var showDrawing = false
    @InspectorState private var magnification = 1.0

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                if generation.partial != nil || generation.candidate != nil || generation.accepted != nil {
                    Picker("Preview", selection: $showDrawing) {
                        Text("Source").tag(false)
                        Text("Drawing").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding([.horizontal, .top])
                }
                if showDrawing, let drawing = generation.candidate?.preview ?? generation.partial ?? generation.accepted?.preview {
                    StrokeSurface(drawing: drawing, sourceImage: nil, magnification: $magnification)
                    HStack {
                        Text(drawingLabel)
                        Spacer()
                        Text("\(drawing.fixture.segmentCount.formatted()) segments")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(12)
                } else {
                    sourcePane
                }
            }
            .frame(minWidth: 320)

            Form {
                Section("Generator") {
                    LabeledContent("Sketch Lines", value: "\(SketchLinesConfiguration.methodID) v\(SketchLinesConfiguration.methodVersion)")
                    ForEach(SketchLinesConfiguration.Setting.allCases) { setting in
                        TextField(setting.label, text: Binding(
                            get: { settings[setting, default: String(setting.initial)] },
                            set: { settings[setting] = $0 }
                        ))
                    }
                }
                Section("Paper and pen") {
                    TextField("Width (mm)", text: $width)
                    TextField("Height (mm)", text: $height)
                    TextField("Margin (mm)", text: $margin)
                    TextField("Black pen width (mm)", text: $penWidth)
                }
                Section("Engine input") {
                    switch configuration {
                    case .success(let configuration):
                        if let source {
                            let raster = configuration.raster(
                                sourceWidth: source.orientedWidth, sourceHeight: source.orientedHeight
                            )
                            LabeledContent("Working raster", value: "\(raster.widthPx) × \(raster.heightPx) px")
                            LabeledContent("Orientation", value: source.orientation == 1 ? "Upright" : "EXIF \(source.orientation) → upright")
                            Text("Settings validated").foregroundStyle(.secondary)
                        }
                    case .failure(let error):
                        Text(error.localizedDescription).foregroundStyle(.red)
                    }
                }
                Section("Drawing") {
                    generationControls
                }
            }
            .formStyle(.grouped)
            .frame(minWidth: 300, idealWidth: 340)
        }
        .toolbar {
            if isActive {
                Button("Open Image", systemImage: "photo") { choosingSource = true }
                    .keyboardShortcut("o")
                    .disabled(loading)
                Button("Export Accepted SVG", systemImage: "square.and.arrow.up", action: exportSVG)
                    .disabled(generation.accepted == nil || exporting || !SVGExport.available)
            }
        }
        .overlay {
            if loading { ProgressView("Reading image…").padding().background(.regularMaterial) }
        }
        .fileImporter(isPresented: $choosingSource, allowedContentTypes: DrawingSource.allowedTypes, onCompletion: open)
        .alert("Unable to Open Image", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {} message: {
            Text(importError ?? "")
        }
        .alert("Unable to Export SVG", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {} message: {
            Text(exportError ?? "")
        }
        .onDisappear { importTask?.cancel() }
    }

    @ViewBuilder
    private var sourcePane: some View {
        if let source {
            VStack(alignment: .leading, spacing: 10) {
                Image(decorative: source.thumbnail, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(source.name).font(.headline)
                Text("\(source.orientedWidth) × \(source.orientedHeight) px")
                    .foregroundStyle(.secondary)
            }
            .padding()
        } else {
            ContentUnavailableView("Open a source image", systemImage: "photo", description: Text("JPEG or PNG"))
        }
    }

    private var drawingLabel: String {
        if generation.candidate != nil { return "Completed candidate" }
        if generation.partial != nil { return "Provisional preview" }
        return "Accepted drawing"
    }

    @ViewBuilder
    private var generationControls: some View {
        if NativeGeneration.available {
            HStack {
                Button(generation.isWorking ? "Restart" : "Generate", action: generate)
                    .disabled(source == nil || (try? configuration.get()) == nil || loading)
                if generation.isWorking {
                    Button("Cancel") { generation.cancel() }
                }
                if generation.candidate != nil {
                    Button("Accept Drawing") { generation.accept() }
                }
            }
            switch generation.phase {
            case .idle: EmptyView()
            case .running(let progress):
                if let fraction = progress.fraction {
                    ProgressView(progress.stage.rawValue, value: fraction)
                } else {
                    ProgressView(progress.stage.rawValue)
                }
            case .cancelling: Text("Canceling…")
            case .cancelled: Text("Generation canceled")
            case .candidate: Text("Generation complete")
            case .accepted: Text("Drawing accepted")
            case .failed(let message): Text(message).foregroundStyle(.red)
            }
        } else {
            Text("Use scripts/run-engine.sh to enable generation.")
                .foregroundStyle(.secondary)
        }
    }

    private func generate() {
        guard let source, let configuration = try? configuration.get() else { return }
        showDrawing = true
        magnification = 1
        generation.submit(.init(source: source, configuration: configuration))
    }

    @MainActor
    private func exportSVG() {
        guard let accepted = generation.accepted, let window = NSApp.keyWindow, !exporting else { return }
        let fixture = accepted.preview.fixture
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        panel.nameFieldStringValue = URL(filePath: accepted.request.source.name).deletingPathExtension().lastPathComponent + ".svg"
        exporting = true
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else {
                exporting = false
                return
            }
            Task { @MainActor in
                defer { exporting = false }
                do {
                    try await Task.detached(priority: .userInitiated) {
                        try SVGExport.write(fixture, to: url)
                    }.value
                } catch {
                    exportError = error.localizedDescription
                }
            }
        }
    }

    private var configuration: Result<SketchLinesConfiguration, Error> {
        Result {
            try SketchLinesConfiguration(values: settings, width: width, height: height, margin: margin, penWidth: penWidth)
        }
    }

    private func open(_ selection: Result<URL, Error>) {
        switch selection {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let url):
            loading = true
            importTask = Task {
                let worker = Task.detached(priority: .userInitiated) { try DrawingSource.load(url) }
                defer { loading = false }
                do {
                    let imported = try await withTaskCancellationHandler(operation: { try await worker.value },
                                                                         onCancel: { worker.cancel() })
                    try Task.checkCancellation()
                    source = imported
                    showDrawing = false
                } catch {
                    if !Task.isCancelled { importError = error.localizedDescription }
                }
            }
        }
    }
}
