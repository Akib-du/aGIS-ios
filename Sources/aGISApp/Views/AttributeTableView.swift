import SwiftUI

struct AttributeTableView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var layer: MapLayer
    @State private var editTarget: EditTarget?
    @State private var searchText = ""
    @State private var showingAddFieldAlert = false
    @State private var newFieldName = ""
    @State private var sortField = "__row__"
    @State private var sortAscending = true

    private struct EditTarget: Identifiable {
        let index: Int
        let id: String
    }

    private var availableSortFields: [String] {
        Set(layer.features.flatMap { Array(($0.properties ?? [:]).keys) }).sorted()
    }

    private var visibleFeatureIndices: [Int] {
        let matching = Array(layer.features.indices).filter { index in
            guard !searchText.isEmpty else { return true }
            let feature = layer.features[index]
            if feature.displayName.localizedCaseInsensitiveContains(searchText) {
                return true
            }
            return (feature.properties ?? [:]).contains { key, value in
                key.localizedCaseInsensitiveContains(searchText)
                    || value.displayString.localizedCaseInsensitiveContains(searchText)
            }
        }

        guard sortField != "__row__" else {
            return sortAscending ? matching : matching.reversed()
        }
        return matching.sorted { leftIndex, rightIndex in
            let left = layer.features[leftIndex]
            let right = layer.features[rightIndex]
            let leftValue = sortField == "__name__"
                ? left.displayName
                : (left.properties?[sortField]?.displayString ?? "")
            let rightValue = sortField == "__name__"
                ? right.displayName
                : (right.properties?[sortField]?.displayString ?? "")

            let comparison: ComparisonResult
            if let leftNumber = Double(leftValue), let rightNumber = Double(rightValue) {
                comparison = leftNumber == rightNumber
                    ? .orderedSame
                    : (leftNumber < rightNumber ? .orderedAscending : .orderedDescending)
            } else {
                comparison = leftValue.localizedStandardCompare(rightValue)
            }
            if comparison == .orderedSame {
                return left.id < right.id
            }
            return sortAscending
                ? comparison == .orderedAscending
                : comparison == .orderedDescending
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Layer information") {
                    LabeledContent("Layer", value: layer.name)
                    LabeledContent("Feature count", value: String(layer.features.count))
                    LabeledContent("CRS", value: layer.crs)
                    Picker("Sort by", selection: $sortField) {
                        Text("Original order").tag("__row__")
                        Text("Feature name").tag("__name__")
                        ForEach(availableSortFields, id: \.self) { field in
                            Text(field).tag(field)
                        }
                    }
                    Toggle("Ascending", isOn: $sortAscending)
                }

                Section("Records • \(visibleFeatureIndices.count)") {
                    ForEach(visibleFeatureIndices, id: \.self) { index in
                        AttributeFeatureRow(
                            rowNumber: index + 1,
                            feature: layer.features[index],
                            onSelect: {
                                editTarget = EditTarget(index: index, id: layer.features[index].id)
                            }
                        )
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                deleteFeature(at: index)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search feature and attributes")
            .overlay {
                if layer.features.isEmpty {
                    ContentUnavailableView(
                        "No features",
                        systemImage: "tablecells",
                        description: Text("This layer has no parsed vector features.")
                    )
                } else if visibleFeatureIndices.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
            .navigationTitle("Attribute table")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddFieldAlert = true
                    } label: {
                        Label("Add field", systemImage: "plus")
                    }
                }
            }
            .alert("Add attribute field", isPresented: $showingAddFieldAlert) {
                TextField("Field name", text: $newFieldName)
                Button("Cancel", role: .cancel) {
                    newFieldName = ""
                }
                Button("Add") {
                    addAttributeField()
                }
            } message: {
                Text("A new empty attribute will be added to every feature.")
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

    private func addAttributeField() {
        let fieldName = newFieldName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fieldName.isEmpty else { return }
        for index in layer.features.indices {
            var properties = layer.features[index].properties ?? [:]
            properties[fieldName] = .null
            layer.features[index].properties = properties
        }
        newFieldName = ""
    }

    private func deleteFeature(at index: Int) {
        guard layer.features.indices.contains(index) else { return }
        layer.features.remove(at: index)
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
    var original: JSONValue
    var id: String { key }

    func typedValue() -> JSONValue {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch original {
        case .number:
            return Double(trimmed).map(JSONValue.number) ?? .string(value)
        case .bool:
            if trimmed.caseInsensitiveCompare("true") == .orderedSame { return .bool(true) }
            if trimmed.caseInsensitiveCompare("false") == .orderedSame { return .bool(false) }
            return .string(value)
        case .null:
            if trimmed.isEmpty { return .null }
            if trimmed.caseInsensitiveCompare("true") == .orderedSame { return .bool(true) }
            if trimmed.caseInsensitiveCompare("false") == .orderedSame { return .bool(false) }
            if let number = Double(trimmed) { return .number(number) }
            return .string(value)
        case .object, .array:
            if let data = trimmed.data(using: .utf8),
               let json = try? JSONDecoder().decode(JSONValue.self, from: data),
               json.arrayValue != nil || isObject(json) {
                return json
            }
            return .string(value)
        case .string:
            return .string(value)
        }
    }

    private func isObject(_ value: JSONValue) -> Bool {
        if case .object = value { return true }
        return false
    }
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
            let original = properties[key] ?? .null
            return EditableAttribute(key: key, value: original.displayString, original: original)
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
                        HStack(spacing: 8) {
                            TextField(attributes[index].key, text: $attributes[index].value, axis: .vertical)
                                .lineLimit(1...3)
                            Button(role: .destructive) {
                                attributes.remove(at: index)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Delete field \(attributes[index].key)")
                        }
                    }
                    Text("Numbers and booleans retain their data type when valid. Use the trash icon to remove a field from this feature.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
                            (item.key, item.typedValue())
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
