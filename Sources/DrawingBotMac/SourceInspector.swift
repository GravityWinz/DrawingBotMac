import SwiftUI

// The property wrapper works with Command Line Tools that omit SwiftUI macros.
private typealias InspectorState<Value> = SwiftUI.State<Value>

struct SourceInspector: View {
    let isActive: Bool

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

    var body: some View {
        HSplitView {
            Group {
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
            }
            .formStyle(.grouped)
            .frame(minWidth: 300, idealWidth: 340)
        }
        .toolbar {
            if isActive {
                Button("Open Image", systemImage: "photo") { choosingSource = true }
                    .keyboardShortcut("o")
                    .disabled(loading)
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
        .onDisappear { importTask?.cancel() }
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
                } catch {
                    if !Task.isCancelled { importError = error.localizedDescription }
                }
            }
        }
    }
}
