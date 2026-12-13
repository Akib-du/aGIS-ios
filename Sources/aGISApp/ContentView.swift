import SwiftUI
import MapKit
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var layers: [MapLayer] = [
        MapLayer(name: "Study area (sample)", kind: .vector, color: .orange)
    ]
    @State private var selectedTab = "Map"
    @State private var selectedLayerID: UUID?
    @State private var isImporting = false
    @State private var alertMessage: String?

    private let tabs = ["Map", "Layout", "Insert", "Edit", "Analysis", "Imagery"]

    var body: some View {
        NavigationSplitView {
            layerSidebar
                .navigationTitle("Contents")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        EditButton()
                    }
                }
        } detail: {
            workspace
                .navigationTitle("aGIS")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            isImporting = true
                        } label: {
                            Label("Add data", systemImage: "plus")
                        }
                        .accessibilityHint("Import GIS files from the Files app")

                        Button {} label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .disabled(true)
                        .accessibilityLabel("Undo (not available yet)")
                    }
                }
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true,
            onCompletion: handleImport
        )
        .alert("aGIS", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
        .tint(.accentColor)
    }

    private var layerSidebar: some View {
        List(selection: $selectedLayerID) {
            Section {
                ForEach(layers) { layer in
                    layerRow(layer)
                        .tag(layer.id)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                removeLayer(layer)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
                .onMove(perform: moveLayers)
                .onDelete(perform: deleteLayers)
            } header: {
                HStack {
                    Text("Layers")
                    Spacer()
                    Text("\(layers.count)")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(layers.count) layers")
                }
            }

            Section("Workspace") {
                Label("Add data", systemImage: "plus.circle")
                    .contentShape(Rectangle())
                    .onTapGesture { isImporting = true }
                Label("Coordinate system", systemImage: "globe")
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 220, ideal: 270)
    }

    private func layerRow(_ layer: MapLayer) -> some View {
        HStack(spacing: 10) {
            Image(systemName: layer.kind.symbol)
                .foregroundStyle(layer.color)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(layer.name)
                    .font(.body)
                    .lineLimit(1)
                Text(layer.sourceURL == nil ? layer.kind.rawValue : "\(layer.kind.rawValue) • local file")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button {
                toggleVisibility(for: layer)
            } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(layer.isVisible ? "Hide \(layer.name)" : "Show \(layer.name)")
        }
        .padding(.vertical, 3)
    }

    private var workspace: some View {
        VStack(spacing: 0) {
            tabBar
            ZStack(alignment: .bottomLeading) {
                Map(initialPosition: .automatic)
                    .mapStyle(.standard)
                    .mapControls {
                        MapCompass()
                        MapScaleView()
                        MapUserLocationButton()
                    }

                VStack(alignment: .leading, spacing: 5) {
                    Label("Native map workspace", systemImage: "map")
                        .font(.caption.weight(.semibold))
                    Text("Imported files are stored locally. GIS layer rendering is the next engine milestone.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding(12)
            }
        }
        .background(Color(uiColor: .systemBackground))
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tabs, id: \.self) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        Text(tab)
                            .font(.subheadline.weight(selectedTab == tab ? .semibold : .regular))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(
                                selectedTab == tab ? Color.accentColor.opacity(0.15) : .clear,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            alertMessage = "Could not open the selected files: \(error.localizedDescription)"
        case .success(let urls):
            importFiles(urls)
        }
    }

    private func importFiles(_ urls: [URL]) {
        let fileManager = FileManager.default
        do {
            let documents = try fileManager.url(
                for: .documentDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let importFolder = documents.appendingPathComponent("ImportedData", isDirectory: true)
            try fileManager.createDirectory(at: importFolder, withIntermediateDirectories: true)

            var importedCount = 0
            for sourceURL in urls {
                let hasAccess = sourceURL.startAccessingSecurityScopedResource()
                defer {
                    if hasAccess { sourceURL.stopAccessingSecurityScopedResource() }
                }

                let destination = importFolder.appendingPathComponent(
                    "\(UUID().uuidString.prefix(8))_\(sourceURL.lastPathComponent)"
                )
                try fileManager.copyItem(at: sourceURL, to: destination)

                let kind = LayerKind.from(fileExtension: destination.pathExtension)
                let layer = MapLayer(
                    name: sourceURL.deletingPathExtension().lastPathComponent,
                    kind: kind,
                    color: color(for: kind),
                    sourceURL: destination
                )
                layers.insert(layer, at: 0)
                selectedLayerID = layer.id
                importedCount += 1
            }

            alertMessage = "Imported \(importedCount) file(s) into aGIS local storage. These files are listed in Contents; spatial rendering and editing are not connected yet."
        } catch {
            alertMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    private func color(for kind: LayerKind) -> Color {
        switch kind {
        case .raster: return .green
        case .vector: return .orange
        case .basemap: return .blue
        case .unknown: return .secondary
        }
    }

    private func toggleVisibility(for layer: MapLayer) {
        guard let index = layers.firstIndex(where: { $0.id == layer.id }) else { return }
        layers[index].isVisible.toggle()
    }

    private func removeLayer(_ layer: MapLayer) {
        layers.removeAll { $0.id == layer.id }
        if selectedLayerID == layer.id { selectedLayerID = nil }
    }

    private func deleteLayers(at offsets: IndexSet) {
        let ids = offsets.map { layers[$0].id }
        layers.removeAll { ids.contains($0.id) }
        if let selectedLayerID, ids.contains(selectedLayerID) {
            self.selectedLayerID = nil
        }
    }

    private func moveLayers(from source: IndexSet, to destination: Int) {
        layers.move(fromOffsets: source, toOffset: destination)
    }
}

#Preview {
    ContentView()
}
