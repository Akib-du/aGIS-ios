import SwiftUI

struct LayerPropertiesView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var layer: MapLayer
    @State private var layerName: String
    @State private var layerColor: Color
    @State private var layerIsVisible: Bool

    init(layer: Binding<MapLayer>) {
        self._layer = layer
        _layerName = State(initialValue: layer.wrappedValue.name)
        _layerColor = State(initialValue: layer.wrappedValue.color)
        _layerIsVisible = State(initialValue: layer.wrappedValue.isVisible)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Layer") {
                    TextField("Layer name", text: $layerName)
                    Toggle("Visible", isOn: $layerIsVisible)
                    ColorPicker("Layer symbol colour", selection: $layerColor)
                }
                Section("Dataset information") {
                    LabeledContent("Type", value: layer.kind.rawValue)
                    LabeledContent("Feature count", value: String(layer.features.count))
                    LabeledContent("CRS", value: layer.crs)
                    if let sourceURL = layer.sourceURL {
                        LabeledContent("Source", value: sourceURL.lastPathComponent)
                    }
                }
                Section {
                    Text("Changing the displayed colour or name does not modify the source dataset. CRS transformation and advanced symbology are handled by the GIS engine when connected.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Layer properties")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let name = layerName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty { layer.name = name }
                        layer.color = layerColor
                        layer.isVisible = layerIsVisible
                        dismiss()
                    }
                }
            }
        }
    }
}
