import SwiftUI

private enum GISProcessingOperation: String, CaseIterable, Identifiable {
    case buffer = "Buffer"
    case clip = "Clip by extent"
    case merge = "Merge"
    case dissolve = "Dissolve"
    case intersection = "Intersection"
    case difference = "Difference"
    case union = "Union"
    case convexHull = "Convex hull"

    var id: String { rawValue }
    var needsOverlay: Bool {
        [.clip, .intersection, .difference, .union, .merge].contains(self)
    }
}

struct GISProcessingToolView: View {
    @Binding var layers: [MapLayer]
    @Binding var activeLayerID: UUID?
    @Environment(\.dismiss) private var dismiss

    @State private var operation: GISProcessingOperation = .buffer
    @State private var sourceLayerID: UUID?
    @State private var overlayLayerID: UUID?
    @State private var distanceText = "100"
    @State private var dissolveBuffer = false
    @State private var dissolveField = ""
    @State private var isProcessing = false
    @State private var statusMessage: String?

    private var vectors: [MapLayer] {
        layers.filter { $0.kind == .vector && !$0.features.isEmpty }
    }

    init(layers: Binding<[MapLayer]>, activeLayerID: Binding<UUID?>) {
        self._layers = layers
        self._activeLayerID = activeLayerID
        let first = activeLayerID.wrappedValue
            ?? layers.wrappedValue.first(where: { $0.kind == .vector && !$0.features.isEmpty })?.id
        _sourceLayerID = State(initialValue: first)
        _overlayLayerID = State(initialValue: layers.wrappedValue.first(where: {
            $0.kind == .vector && !$0.features.isEmpty && $0.id != first
        })?.id)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tool") {
                    Picker("Operation", selection: $operation) {
                        ForEach(GISProcessingOperation.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .onChange(of: operation) { _, newValue in
                        if newValue == .dissolve { dissolveField = availableFields.first ?? "" }
                    }
                    Text(description)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Input") {
                    if vectors.isEmpty {
                        ContentUnavailableView("No vector layers", systemImage: "point.3.connected.trianglepath.dotted")
                    } else {
                        Picker("Input layer", selection: $sourceLayerID) {
                            ForEach(vectors) { layer in
                                Text(layer.name).tag(Optional(layer.id))
                            }
                        }
                        if operation.needsOverlay {
                            Picker("Overlay layer", selection: $overlayLayerID) {
                                ForEach(vectors.filter { $0.id != sourceLayerID }) { layer in
                                    Text(layer.name).tag(Optional(layer.id))
                                }
                            }
                        }
                    }
                }

                if operation == .buffer {
                    Section("Buffer parameters") {
                        TextField("Distance in metres", text: $distanceText)
                            .keyboardType(.decimalPad)
                        Toggle("Dissolve overlapping buffers", isOn: $dissolveBuffer)
                    }
                }

                if operation == .dissolve {
                    Section("Dissolve field") {
                        Picker("Attribute", selection: $dissolveField) {
                            ForEach(availableFields, id: \.self) { field in
                                Text(field).tag(field)
                            }
                        }
                    }
                }

                Section {
                    Button {
                        run()
                    } label: {
                        HStack {
                            Spacer()
                            if isProcessing {
                                ProgressView("Processing…")
                            } else {
                                Label("Run \(operation.rawValue)", systemImage: "play.fill")
                            }
                            Spacer()
                        }
                    }
                    .disabled(!canRun)
                }
            }
            .navigationTitle("Geoprocessing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
            .alert("Geoprocessing", isPresented: Binding(
                get: { statusMessage != nil },
                set: { if !$0 { statusMessage = nil } }
            )) {
                Button("OK", role: .cancel) { statusMessage = nil }
            } message: {
                Text(statusMessage ?? "")
            }
        }
    }

    private var source: MapLayer? { vectors.first(where: { $0.id == sourceLayerID }) }
    private var overlay: MapLayer? { vectors.first(where: { $0.id == overlayLayerID }) }
    private var availableFields: [String] {
        Array(Set((source?.features ?? []).flatMap { Array(($0.properties ?? [:]).keys) })).sorted()
    }
    private var distance: Double? {
        guard let d = Double(distanceText), d.isFinite, d > 0 else { return nil }
        return d
    }
    private var canRun: Bool {
        guard !isProcessing, source != nil else { return false }
        if operation == .buffer { return distance != nil }
        if operation == .dissolve { return !dissolveField.isEmpty }
        if operation.needsOverlay { return overlay != nil }
        return true
    }

    private var description: String {
        switch operation {
        case .buffer: return "Create a metric buffer around points, lines or polygons. Distance is measured in metres."
        case .clip: return "Keep input features inside the bounding extent of the overlay layer."
        case .merge: return "Append the features of two vector layers into one output layer."
        case .dissolve: return "Merge polygon features that share the selected attribute value."
        case .intersection: return "Create polygon areas shared by each input feature and the overlay."
        case .difference: return "Subtract the overlay polygon area from each input polygon."
        case .union: return "Combine each input polygon with the overlay polygon."
        case .convexHull: return "Create a convex hull around all input feature coordinates."
        }
    }

    private func run() {
        guard let source else { return }
        let input = source.features
        let overlayFeatures = overlay?.features ?? []
        let sourceName = source.name
        let selectedOperation = operation
        let selectedDistance = distance ?? 0
        let selectedDissolve = dissolveBuffer
        let field = dissolveField

        isProcessing = true
        Task {
            do {
                let output = try await Task.detached(priority: .userInitiated) {
                    switch selectedOperation {
                    case .buffer:
                        return try GISProcessingService.buffer(
                            features: input,
                            distanceMeters: selectedDistance,
                            dissolve: selectedDissolve
                        )
                    case .clip:
                        return try GISProcessingService.clip(features: input, byMask: overlayFeatures)
                    case .merge:
                        return try GISProcessingService.merge(first: input, second: overlayFeatures)
                    case .dissolve:
                        return try GISProcessingService.dissolve(features: input, by: field)
                    case .intersection:
                        return try GISProcessingService.polygonOverlay(
                            sourceFeatures: input, maskFeatures: overlayFeatures, operation: .intersection
                        )
                    case .difference:
                        return try GISProcessingService.polygonOverlay(
                            sourceFeatures: input, maskFeatures: overlayFeatures, operation: .difference
                        )
                    case .union:
                        return try GISProcessingService.polygonOverlay(
                            sourceFeatures: input, maskFeatures: overlayFeatures, operation: .union
                        )
                    case .convexHull:
                        return try GISProcessingService.convexHull(features: input)
                    }
                }.value

                guard !output.isEmpty else {
                    isProcessing = false
                    statusMessage = "The operation completed but returned no features. Check the geometry type and spatial overlap."
                    return
                }
                let label = selectedOperation == .buffer ? "_Buffer_\(Int(selectedDistance))m" : "_\(selectedOperation.rawValue.replacingOccurrences(of: " ", with: ""))"
                let result = MapLayer(
                    name: "\(sourceName)\(label)",
                    kind: .vector,
                    color: .purple,
                    features: output,
                    crs: "EPSG:4326"
                )
                layers.insert(result, at: 0)
                activeLayerID = result.id
                isProcessing = false
                dismiss()
            } catch {
                isProcessing = false
                statusMessage = error.localizedDescription
            }
        }
    }
}
