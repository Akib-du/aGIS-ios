import SwiftUI
import UIKit

struct ContentView: View {
    @State private var layers: [MapLayer] = [
        MapLayer(name: "World imagery", kind: .basemap, color: .gray),
        MapLayer(name: "Study area", kind: .vector, color: .orange),
        MapLayer(name: "Elevation", kind: .raster, color: .green)
    ]
    @State private var selectedTab = "Map"
    @State private var selectedLayerID: UUID?

    private let tabs = ["Map", "Edit", "Analysis", "Imagery", "Layout"]

    var body: some View {
        NavigationSplitView {
            layerSidebar
                .navigationTitle("Contents")
                .navigationBarTitleDisplayMode(.inline)
        } detail: {
            workspace
                .navigationTitle("aGIS")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            // Project creation will be implemented with the project document model.
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add data")

                        Button {
                            // Undo stack will be added with editable map operations.
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .accessibilityLabel("Undo")
                    }
                }
        }
        .tint(.accentColor)
    }

    private var layerSidebar: some View {
        List(selection: $selectedLayerID) {
            Section("Layers") {
                ForEach(layers) { layer in
                    HStack(spacing: 10) {
                        Image(systemName: layer.kind.symbol)
                            .foregroundStyle(layer.color)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(layer.name)
                                .font(.body)
                            Text(layer.kind.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            toggleVisibility(for: layer)
                        } label: {
                            Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(layer.isVisible ? "Hide \(layer.name)" : "Show \(layer.name)")
                    }
                    .tag(layer.id)
                }
            }

            Section {
                Label("Add data", systemImage: "plus.circle")
                Label("Coordinate system", systemImage: "globe")
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 220, ideal: 260)
    }

    private var workspace: some View {
        VStack(spacing: 0) {
            tabBar
            ZStack {
                Color(uiColor: .secondarySystemBackground)
                MapWorkspacePlaceholder(layers: layers)
                    .padding(12)
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 6) {
                    Image(systemName: "location")
                    Text("Map view • GIS engine not connected")
                }
                .font(.caption2)
                .padding(8)
                .background(.regularMaterial, in: Capsule())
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

    private func toggleVisibility(for layer: MapLayer) {
        guard let index = layers.firstIndex(where: { $0.id == layer.id }) else { return }
        layers[index].isVisible.toggle()
    }
}

private struct MapWorkspacePlaceholder: View {
    let layers: [MapLayer]

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(uiColor: .systemBackground))
                Canvas { context, size in
                    var grid = Path()
                    stride(from: 0.0, through: size.width, by: 32).forEach { x in
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    stride(from: 0.0, through: size.height, by: 32).forEach { y in
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    context.stroke(grid, with: .color(.secondary.opacity(0.12)), lineWidth: 0.5)

                    var studyArea = Path()
                    studyArea.move(to: CGPoint(x: size.width * 0.22, y: size.height * 0.34))
                    studyArea.addLine(to: CGPoint(x: size.width * 0.47, y: size.height * 0.20))
                    studyArea.addLine(to: CGPoint(x: size.width * 0.76, y: size.height * 0.38))
                    studyArea.addLine(to: CGPoint(x: size.width * 0.68, y: size.height * 0.72))
                    studyArea.addLine(to: CGPoint(x: size.width * 0.35, y: size.height * 0.78))
                    studyArea.closeSubpath()
                    context.fill(studyArea, with: .color(.orange.opacity(0.12)))
                    context.stroke(studyArea, with: .color(.orange), lineWidth: 2)
                }

                VStack(spacing: 8) {
                    Image(systemName: "map")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("Map workspace")
                        .font(.headline)
                    Text("The native GIS rendering engine will be integrated here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                }
                .padding()
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(.quaternary, lineWidth: 1)
            }
        }
    }
}

#Preview {
    ContentView()
}
