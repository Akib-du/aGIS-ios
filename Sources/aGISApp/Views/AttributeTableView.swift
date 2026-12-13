import SwiftUI

struct AttributeTableView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var layer: MapLayer
    @State private var editTarget: EditTarget?

    private struct EditTarget: Identifiable {
        let index: Int
        let id: String
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Layer information") {
                    LabeledContent("Layer", value: layer.name)
                    LabeledContent("Feature count", value: String(layer.features.count))
                    LabeledContent("CRS", value: layer.crs)
                }

                Section("Records") {
                    ForEach(layer.features.indices, id: \.self) { index in
                        AttributeFeatureRow(
                            rowNumber: index + 1,
                            feature: layer.features[index],
                            onSelect: {
                                editTarget = EditTarget(index: index, id: layer.features[index].id)
                            }
                        )
                    }
                }
            }
            .overlay {
                if layer.features.isEmpty {
                    ContentUnavailableView(
                        "No features",
                        systemImage: "tablecells",
                        description: Text("This layer has no parsed vector features.")
                    )
                }
            }
            .navigationTitle("Attribute table")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $editTarget) { target in
                if layer.features.indices.contains(target.index) {
                    FeatureAttributeEditor(feature: layer.features[target.index]) { updated in
                        layer.features[target.index] = updated
                    }
                }
            }
        }
    }
}

private struct AttributeFeatureRow: View {
    let rowNumber: Int
    let feature: GeoJSONFeature
    let onSelect: () -> Void

    private var propertyKeys: [String] {
        (feature.properties ?? [:]).keys.sorted()
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(feature.displayName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("#\(rowNumber)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if propertyKeys.isEmpty {
                    Text("No attributes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(propertyKeys, id: \.self) { key in
                        AttributeValueRow(
                            key: key,
                            value: feature.properties?[key]?.displayString ?? ""
                        )
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct AttributeValueRow: View {
    let key: String
    let value: String

    var body: some View {
        HStack(alignment: .top) {
            Text(key)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .font(.caption)
    }
}

private struct EditableAttribute: Identifiable {
    var key: String
    var value: String
    var id: String { key }
}

private struct FeatureAttributeEditor: View {
    @Environment(\.dismiss) private var dismiss
    let feature: GeoJSONFeature
    let onSave: (GeoJSONFeature) -> Void
    @State private var attributes: [EditableAttribute]

    init(feature: GeoJSONFeature, onSave: @escaping (GeoJSONFeature) -> Void) {
        self.feature = feature
        self.onSave = onSave
        let properties = feature.properties ?? [:]
        let rows = properties.keys.sorted().map { key in
            EditableAttribute(key: key, value: properties[key]?.displayString ?? "")
        }
        _attributes = State(initialValue: rows)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Feature") {
                    LabeledContent("ID", value: feature.id)
                    LabeledContent("Geometry", value: feature.geometry?.type ?? "Null")
                }
                Section("Attributes") {
                    ForEach(attributes.indices, id: \.self) { index in
                        TextField(attributes[index].key, text: $attributes[index].value, axis: .vertical)
                            .lineLimit(1...3)
                    }
                }
            }
            .navigationTitle("Edit attributes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let values = attributes.map { item in
                            (item.key, JSONValue.string(item.value))
                        }
                        var updated = feature
                        updated.properties = Dictionary(uniqueKeysWithValues: values)
                        onSave(updated)
                        dismiss()
                    }
                }
            }
        }
    }
}
