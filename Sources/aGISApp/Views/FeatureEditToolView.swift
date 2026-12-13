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
    @State private var vertexNumberText = "1"
    @State private var vertexEastText = "0"
    @State private var vertexNorthText = "0"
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
    private var vertexCount: Int {
        selectedFeature.map(FeatureGeometryEditService.vertexCount(in:)) ?? 0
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
                        Text("\(vertexCount) coordinate vertex/vertices")
                            .font(.caption)
                            .foregroundStyle(.secondary)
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

                Section("Move vertex") {
                    HStack {
                        Text("Vertex (1–\(max(1, vertexCount)))")
                        Spacer()
                        TextField("Index", text: $vertexNumberText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("East / West (m)")
                        Spacer()
                        TextField("Metres", text: $vertexEastText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                    }
                    HStack {
                        Text("North / South (m)")
                        Spacer()
                        TextField("Metres", text: $vertexNorthText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                    }
                    Button {
                        moveVertex()
                    } label: {
                        Label("Move selected vertex", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    }
                    .disabled(
                        selectedFeature == nil
                            || vertexIndex == nil
                            || vertexEastValue == nil
                            || vertexNorthValue == nil
                    )
                }

                Section("Geometry validation") {
                    Button {
                        validateGeometry()
                    } label: {
                        Label("Validate selected geometry", systemImage: "checkmark.seal")
                    }
                    .disabled(selectedFeature == nil)
                    Text("Checks coordinate ranges, minimum line vertices and closed polygon rings.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
    private var vertexIndex: Int? {
        guard let value = Int(vertexNumberText), value > 0, value <= vertexCount else { return nil }
        return value
    }
    private var vertexEastValue: Double? {
        guard let value = Double(vertexEastText), value.isFinite else { return nil }
        return value
    }
    private var vertexNorthValue: Double? {
        guard let value = Double(vertexNorthText), value.isFinite else { return nil }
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

    private func moveVertex() {
        guard let layerIndex = selectedLayerIndex,
              let featureIndex = selectedFeatureIndex,
              let vertex = vertexIndex,
              let east = vertexEastValue,
              let north = vertexNorthValue else { return }
        let original = layers[layerIndex].features[featureIndex]
        guard let updated = FeatureGeometryEditService.movedVertex(
            in: original,
            oneBasedIndex: vertex,
            eastMeters: east,
            northMeters: north
        ) else {
            errorMessage = "The requested vertex could not be moved."
            return
        }
        recordEdit()
        layers[layerIndex].features[featureIndex] = updated
        activeLayerID = layers[layerIndex].id
        errorMessage = "Vertex \(vertex) moved. Export the layer to save the modified geometry to a new dataset."
    }

    private func validateGeometry() {
        guard let feature = selectedFeature else { return }
        switch FeatureGeometryEditService.validate(feature) {
        case .success:
            errorMessage = "Geometry validation passed."
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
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
