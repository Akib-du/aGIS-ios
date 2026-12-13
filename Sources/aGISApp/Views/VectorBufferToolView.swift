import SwiftUI

struct VectorBufferToolView: View {
    @Binding var layers: [MapLayer]
    @Binding var activeLayerID: UUID?
    @Environment(\.dismiss) private var dismiss

    @State private var sourceLayerID: UUID?
    @State private var distanceText = "100"
    @State private var dissolve = false
    @State private var isProcessing = false
    @State private var errorMessage: String?

    private var vectorLayers: [MapLayer] {
        layers.filter { $0.kind == .vector && !$0.features.isEmpty }
    }

    init(layers: Binding<[MapLayer]>, activeLayerID: Binding<UUID?>) {
        self._layers = layers
        self._activeLayerID = activeLayerID
        let initial = activeLayerID.wrappedValue
            ?? layers.wrappedValue.first(where: { $0.kind == .vector && !$0.features.isEmpty })?.id
        _sourceLayerID = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Input layer") {
                    if vectorLayers.isEmpty {
                        ContentUnavailableView(
                            "No vector features",
                            systemImage: "point.3.connected.trianglepath.dotted",
                            description: Text("Import GeoJSON, KML or a supported vector dataset first.")
                        )
                    } else {
                        Picker("Source layer", selection: $sourceLayerID) {
                            ForEach(vectorLayers) { layer in
                                Text(layer.name).tag(Optional(layer.id))
                            }
                        }
                        Text("\(selectedSource?.features.count ?? 0) feature(s)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Buffer parameters") {
                    HStack {
                        Text("Distance")
                        Spacer()
                        TextField("Metres", text: $distanceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 120)
                    }
                    Toggle("Dissolve overlapping areas", isOn: $dissolve)
                    Text("Distance is processed in metres after projecting geometries to EPSG:3857. Output is reprojected to EPSG:4326.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button {
                        runBuffer()
                    } label: {
                        HStack {
                            Spacer()
                            if isProcessing {
                                ProgressView()
                                Text("Processing…")
                            } else {
                                Label("Run Buffer", systemImage: "circle.dashed.inset.filled")
                            }
                            Spacer()
                        }
                    }
                    .disabled(isProcessing || selectedSource == nil || parsedDistance == nil)
                }
            }
            .navigationTitle("Vector Buffer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
            .alert("Buffer", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var selectedSource: MapLayer? {
        guard let sourceLayerID else { return nil }
        return vectorLayers.first(where: { $0.id == sourceLayerID })
    }

    private var parsedDistance: Double? {
        guard let value = Double(distanceText), value.isFinite, value > 0 else { return nil }
        return value
    }

    private func runBuffer() {
        guard let source = selectedSource, let distance = parsedDistance else { return }
        let inputFeatures = source.features
        let sourceName = source.name
        let shouldDissolve = dissolve
        isProcessing = true

        Task {
            do {
                let outputFeatures = try await Task.detached(priority: .userInitiated) {
                    try GISProcessingService.buffer(
                        features: inputFeatures,
                        distanceMeters: distance,
                        dissolve: shouldDissolve
                    )
                }.value

                let outputLayer = MapLayer(
                    name: "\(sourceName)_Buffer_\(Int(distance))m",
                    kind: .vector,
                    color: .purple,
                    features: outputFeatures,
                    crs: "EPSG:4326"
                )
                layers.insert(outputLayer, at: 0)
                activeLayerID = outputLayer.id
                isProcessing = false
                dismiss()
            } catch {
                isProcessing = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
