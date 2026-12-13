import SwiftUI

struct FeatureEditToolView: View {
    @Binding var layers: [MapLayer]
    @Binding var activeLayerID: UUID?
    @Binding var undoStack: [[MapLayer]]
    @Binding var redoStack: [[MapLayer]]
    @Environment(\.dismiss) private var dismiss

    @State private var layerID: UUID?
    @State private var featureID: String?
    @State private var eastText = "0"
    @State private var northText = "0"
    @State private var errorMessage: String?

    private var vectorLayers: [MapLayer] {
        layers.filter { $0.kind == .vector && !$0.features.isEmpty }
    }
    private var selectedLayerIndex: Int? {
        guard let layerID else { return nil }
        return layers.firstIndex(where: { $0.id == layerID })
    }
    private var selectedLayer: MapLayer? {
        guard let index = selectedLayerIndex else { return nil }
        return layers[index]
    }
    private var selectedFeatureIndex: Int? {
        guard let featureID else { return nil }
        return selectedLayer?.features.firstIndex(where: { $0.id == featureID })
    }
    private var selectedFeature: GeoJSONFeature? {
        guard let layer = selectedLayer, let index = selectedFeatureIndex else { return nil }
        return layer.features[index]
    }

    init(
        layers: Binding<[MapLayer]>,
        activeLayerID: Binding<UUID?>,
        undoStack: Binding<[[MapLayer]]>,
        redoStack: Binding<[[MapLayer]]>
    ) {
        self._layers = layers
        self._activeLayerID = activeLayerID
        self._undoStack = undoStack
        self._redoStack = redoStack
        let first = activeLayerID.wrappedValue
            ?? layers.wrappedValue.first(where: { $0.kind == .vector && !$0.features.isEmpty })?.id
        _layerID = State(initialValue: first)
        _featureID = State(initialValue: layers.wrappedValue.first(where: { $0.id == first })?.features.first?.id)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Target") {
                    if vectorLayers.isEmpty {
                        ContentUnavailableView("No vector features", systemImage: "pencil.and.outline")
                    } else {
                        Picker("Layer", selection: $layerID) {
                            ForEach(vectorLayers) { layer in
                                Text(layer.name).tag(Optional(layer.id))
                            }
                        }
                        .onChange(of: layerID) { _, newValue in
                            featureID = vectorLayers.first(where: { $0.id == newValue })?.features.first?.id
                        }
                        Picker("Feature", selection: $featureID) {
                            ForEach(selectedLayer?.features ?? []) { feature in
                                Text(feature.displayName).tag(Optional(feature.id))
                            }
                        }
                    }
                }

                Section("Move feature") {
                    HStack {
                        Text("East / West (m)")
                        Spacer()
                        TextField("Metres", text: $eastText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                    }
                    HStack {
                        Text("North / South (m)")
                        Spacer()
                        TextField("Metres", text: $northText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                    }
                    Text("Moves every vertex in the selected feature using a local east/north offset approximation. The original source file is not overwritten.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button {
                        moveFeature()
                    } label: {
                        Label("Apply move", systemImage: "move.3d")
                    }
                    .disabled(selectedFeature == nil || eastValue == nil || northValue == nil)
                }

                Section("Feature operations") {
                    Button(role: .destructive) {
                        deleteFeature()
                    } label: {
                        Label("Delete selected feature", systemImage: "trash")
                    }
                    .disabled(selectedFeature == nil)
                }
            }
            .navigationTitle("Feature editing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Feature editing", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var eastValue: Double? {
        guard let value = Double(eastText), value.isFinite else { return nil }
        return value
    }
    private var northValue: Double? {
        guard let value = Double(northText), value.isFinite else { return nil }
        return value
    }

    private func recordEdit() {
        undoStack.append(layers)
        if undoStack.count > 30 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func moveFeature() {
        guard let layerIndex = selectedLayerIndex,
              let featureIndex = selectedFeatureIndex,
              let east = eastValue,
              let north = northValue else { return }
        recordEdit()
        let original = layers[layerIndex].features[featureIndex]
        layers[layerIndex].features[featureIndex] = FeatureGeometryEditService.translated(
            original,
            eastMeters: east,
            northMeters: north
        )
        activeLayerID = layers[layerIndex].id
        errorMessage = "Feature geometry moved in the project layer. Export the layer to save the modified geometry to a new dataset."
    }

    private func deleteFeature() {
        guard let layerIndex = selectedLayerIndex,
              let featureIndex = selectedFeatureIndex else { return }
        recordEdit()
        layers[layerIndex].features.remove(at: featureIndex)
        featureID = layers[layerIndex].features.first?.id
        activeLayerID = layers[layerIndex].id
    }
}
