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
            Group {
                if layer.features.isEmpty {
                    ContentUnavailableView(
                        "No features",
                        systemImage: "tablecells",
                        description: Text("This layer has no parsed vector features.")
                    )
                } else {
                    List {
                        Section {
                            LabeledContent("Layer", value: layer.name)
                            LabeledContent("Feature count", value: "\(layer.features.count)")
                            LabeledContent("CRS", value: layer.crs)
                        }
                        ForEach(Array(layer.features.enumerated()), id: \.element.id) { index, feature in
                            Button {
                                editTarget = EditTarget(index: index, id: feature.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(feature.displayName)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Text("#\(index + 1)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    if let properties = feature.properties, !properties.isEmpty {
                                        ForEach(properties.keys.sorted(), id: \.self) { key in
                                            HStack(alignment: .top) {
                                                Text(key)
                                                    .foregroundStyle(.secondary)
                                                Spacer(minLength: 12)
                                                Text(properties[key]?.displayString ?? "")
                                                    .foregroundStyle(.primary)
                                                    .multilineTextAlignment(.trailing)
                                                    .lineLimit(2)
                                            }
                                            .font(.caption)
                                        }
                                    } else {
                                        Text("No attributes")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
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

private struct FeatureAttributeEditor: View {
    @Environment(\.dismiss) private var dismiss
    let feature: GeoJSONFeature
    let onSave: (GeoJSONFeature) -> Void
    @State private var attributes: [EditableAttribute]

    private struct EditableAttribute: Identifiable {
        var key: String
        var value: String
        var id: String { key }
    }

    init(feature: GeoJSONFeature, onSave: @escaping (GeoJSONFeature) -> Void) {
        self.feature = feature
        self.onSave = onSave
        _attributes = State(initialValue: (feature.properties ?? [:]).keys.sorted().map { key in
            EditableAttribute(key: key, value: feature.properties?[key]?.displayString ?? "")
        })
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
                        var updated = feature
                        updated.properties = Dictionary(
                            uniqueKeysWithValues: attributes.map { ($0.key, JSONValue.string($0.value)) }
                        )
                        onSave(updated)
                        dismiss()
                    }
                }
            }
        }
    }
}
