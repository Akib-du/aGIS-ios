import SwiftUI
import MapKit
import GDALKit
import UniformTypeIdentifiers
import ZIPFoundation

private struct RasterMapImage: @unchecked Sendable {
    let image: CGImage
    let bounds: MercatorBounds
}

private struct RasterMapReference: @unchecked Sendable {
    let raster: GDALRaster
}

private struct RasterGeographicBounds {
    let northWest: CLLocationCoordinate2D
    let southEast: CLLocationCoordinate2D
    let center: CLLocationCoordinate2D
}

private struct PendingGeoPackage: Identifiable {
    let id = UUID()
    let url: URL
    let displayName: String
    let tables: [String]
}

private struct PendingFileGeodatabase: Identifiable {
    let id = UUID()
    let url: URL
    let displayName: String
    let layers: [String]
}

private enum GISBasemap: String, CaseIterable, Identifiable {
    case standard = "Road"
    case imagery = "Satellite"
    case hybrid = "Hybrid"

    var id: String { rawValue }

    var style: MapStyle {
        switch self {
        case .standard: return .standard
        case .imagery: return .imagery
        case .hybrid: return .hybrid
        }
    }
}

struct ContentView: View {
    @State private var layers: [MapLayer] = []
    @State private var rasterMapImages: [UUID: RasterMapImage] = [:]
    @State private var undoStack: [[MapLayer]] = []
    @State private var redoStack: [[MapLayer]] = []
    @State private var selectedTab = "Map"
    @State private var selectedLayerID: UUID?
    @State private var isImportingData = false
    @State private var isOpeningProject = false
    @State private var isExportingProject = false
    @State private var isExportingGeoJSON = false
    @State private var geoJSONExportData = Data()
    @State private var geoJSONExportFilename = "Layer.geojson"
    @State private var isExportingKML = false
    @State private var kmlExportData = Data()
    @State private var kmlExportFilename = "Layer.kml"
    @State private var isExportingKMZ = false
    @State private var kmzExportData = Data()
    @State private var kmzExportFilename = "Layer.kmz"
    @State private var isExportingShapefile = false
    @State private var shapefileExportData = Data()
    @State private var shapefileExportFilename = "Layer.zip"
    @State private var isExportingGeoPackage = false
    @State private var geoPackageExportData = Data()
    @State private var geoPackageExportFilename = "Layer.gpkg"
    @State private var attributeLayerID: UUID?
    @State private var showAttributeTable = false
    @State private var selectedBasemap: GISBasemap = .standard
    @State private var currentMapCoordinate = CLLocationCoordinate2D(latitude: 23.8103, longitude: 90.4125)
    @State private var currentMapZoom = 6.0
    @State private var placemarks: [GISPlacemark] = []
    @State private var selectedXYZProvider: XYZBasemapProvider?
    @State private var showXYZBasemap = false
    @State private var showCoordinateTransform = false
    @State private var propertiesLayerID: UUID?
    @State private var showLayerProperties = false
    @State private var showBufferTool = false
    @State private var showGeoprocessing = false
    @State private var showRasterAnalysis = false
    @State private var showFeatureEditor = false
    @State private var showLayoutTool = false
    @State private var isSnappingEnabled = true
    @State private var pendingGeoPackage: PendingGeoPackage?
    @State private var pendingFileGeodatabase: PendingFileGeodatabase?
    @State private var offlineBasemapLayerID: UUID?
    @State private var showOfflineBasemap = false
    @State private var rasterPreviewLayerID: UUID?
    @State private var showRasterPreview = false
    @State private var digitizingGeometryType: String?
    @State private var digitizingLayerID: UUID?
    @State private var sketchCoordinates: [CLLocationCoordinate2D] = []
    @State private var alertMessage: String?

    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 23.8103, longitude: 90.4125),
            span: MKCoordinateSpan(latitudeDelta: 8, longitudeDelta: 8)
        )
    )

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
                        Menu {
                            Button {
                                isImportingData = true
                            } label: {
                                Label("Add data", systemImage: "plus")
                            }
                            Button {
                                isOpeningProject = true
                            } label: {
                                Label("Open aGIS project", systemImage: "folder")
                            }
                            Button {
                                isExportingProject = true
                            } label: {
                                Label("Save project", systemImage: "square.and.arrow.down")
                            }
                            .disabled(layers.isEmpty && placemarks.isEmpty)
                            Button {
                                addPlacemarkAtMapCenter()
                            } label: {
                                Label("Add placemark at map center", systemImage: "mappin.and.ellipse")
                            }
                            Button {
                                showCoordinateTransform = true
                            } label: {
                                Label("Coordinate transform", systemImage: "arrow.left.arrow.right")
                            }
                            Button {
                                undo()
                            } label: {
                                Label("Undo", systemImage: "arrow.uturn.backward")
                            }
                            .disabled(undoStack.isEmpty)
                            Button {
                                redo()
                            } label: {
                                Label("Redo", systemImage: "arrow.uturn.forward")
                            }
                            .disabled(redoStack.isEmpty)
                            Divider()
                            Button {
                                undoSketchVertex()
                            } label: {
                                Label("Undo last sketch vertex", systemImage: "arrow.uturn.backward.circle")
                            }
                            .disabled(sketchCoordinates.isEmpty)
                            Button {
                                isSnappingEnabled.toggle()
                            } label: {
                                Label(isSnappingEnabled ? "Disable vertex snapping" : "Enable vertex snapping", systemImage: "dot.scope")
                            }
                            Divider()
                            Button {
                                attributeLayerID = selectedLayerID ?? layers.first?.id
                                showAttributeTable = true
                            } label: {
                                Label("Attribute table", systemImage: "tablecells")
                            }
                            .disabled(selectedLayer?.features.isEmpty != false)
                            Button {
                                prepareGeoJSONExport()
                            } label: {
                                Label("Export selected as GeoJSON", systemImage: "square.and.arrow.up")
                            }
                            .disabled(selectedLayer?.features.isEmpty != false)
                            Button {
                                prepareKMLExport()
                            } label: {
                                Label("Export selected as KML", systemImage: "map")
                            }
                            .disabled(selectedLayer?.features.isEmpty != false)
                            Button {
                                prepareKMZExport()
                            } label: {
                                Label("Export selected as KMZ", systemImage: "archivebox")
                            }
                            .disabled(selectedLayer?.features.isEmpty != false)
                            Button {
                                prepareShapefileExport()
                            } label: {
                                Label("Export selected as Shapefile ZIP", systemImage: "shippingbox")
                            }
                            .disabled(selectedLayer?.features.isEmpty != false)
                            Button {
                                prepareGeoPackageExport()
                            } label: {
                                Label("Export selected as GeoPackage", systemImage: "cylinder")
                            }
                            .disabled(selectedLayer?.features.isEmpty != false)
                            Divider()
                            Menu("Create vector layer") {
                                Button("Point layer") { startDigitizing("Point") }
                                Button("Line layer") { startDigitizing("LineString") }
                                Button("Polygon layer") { startDigitizing("Polygon") }
                            }
                            Button("Finish sketch") {
                                finishDigitizing()
                            }
                            .disabled(digitizingGeometryType == nil || digitizingGeometryType == "Point")
                            Button("Stop digitizing") {
                                cancelDigitizing()
                            }
                            .disabled(digitizingGeometryType == nil)
                        } label: {
                            Label("Project", systemImage: "square.stack.3d.up")
                        }
                    }
                }
        }
        .fileImporter(
            isPresented: $isImportingData,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true,
            onCompletion: handleDataImport
        )
        .fileImporter(
            isPresented: $isOpeningProject,
            allowedContentTypes: [.json, .data],
            allowsMultipleSelection: true,
            onCompletion: handleProjectOpen
        )
        .fileExporter(
            isPresented: $isExportingProject,
            document: GISProjectDocument(
                project: makeProject(),
                sourceURLs: Dictionary(uniqueKeysWithValues: layers.compactMap { layer in
                    layer.sourceURL.map { (layer.id.uuidString, $0) }
                }),
                rasterCacheURLs: Dictionary(uniqueKeysWithValues: layers.compactMap { layer in
                    layer.rasterCacheURL.map { (layer.id.uuidString, $0) }
                })
            ),
            contentType: .data,
            defaultFilename: "aGIS_Project.agis",
            onCompletion: handleProjectSave
        )
        .fileExporter(
            isPresented: $isExportingGeoJSON,
            document: GeoJSONFileDocument(data: geoJSONExportData),
            contentType: .json,
            defaultFilename: geoJSONExportFilename,
            onCompletion: handleGeoJSONSave
        )
        .fileExporter(
            isPresented: $isExportingKML,
            document: KMLFileDocument(data: kmlExportData),
            contentType: .xml,
            defaultFilename: kmlExportFilename,
            onCompletion: handleKMLSave
        )
        .fileExporter(
            isPresented: $isExportingKMZ,
            document: KMZFileDocument(data: kmzExportData),
            contentType: .zip,
            defaultFilename: kmzExportFilename,
            onCompletion: handleKMZSave
        )
        .fileExporter(
            isPresented: $isExportingShapefile,
            document: GISBinaryFileDocument(data: shapefileExportData),
            contentType: .zip,
            defaultFilename: shapefileExportFilename,
            onCompletion: handleShapefileSave
        )
        .fileExporter(
            isPresented: $isExportingGeoPackage,
            document: GISBinaryFileDocument(data: geoPackageExportData),
            contentType: .data,
            defaultFilename: geoPackageExportFilename,
            onCompletion: handleGeoPackageSave
        )
        .sheet(isPresented: $showAttributeTable) {
            if let layerID = attributeLayerID,
               let index = layers.firstIndex(where: { $0.id == layerID }) {
                AttributeTableView(layer: $layers[index])
            } else {
                ContentUnavailableView("Layer unavailable", systemImage: "tablecells")
            }
        }
        .sheet(isPresented: $showBufferTool) {
            VectorBufferToolView(layers: $layers, activeLayerID: $selectedLayerID)
        }
        .sheet(isPresented: $showGeoprocessing) {
            GISProcessingToolView(layers: $layers, activeLayerID: $selectedLayerID)
        }
        .sheet(isPresented: $showRasterAnalysis) {
            RasterAnalysisToolView(layers: $layers, activeLayerID: $selectedLayerID)
        }
        .sheet(isPresented: $showFeatureEditor) {
            FeatureEditToolView(
                layers: $layers,
                activeLayerID: $selectedLayerID,
                undoStack: $undoStack,
                redoStack: $redoStack
            )
        }
        .sheet(isPresented: $showLayoutTool) {
            LayoutExportToolView(layers: layers)
        }
        .sheet(item: $pendingGeoPackage) { package in
            NavigationStack {
                List {
                    Section {
                        Text(package.displayName)
                            .font(.headline)
                        Text("Choose a vector feature table to add as a map layer. You can add more than one table.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Section("Feature tables") {
                        ForEach(package.tables, id: \.self) { table in
                            Button {
                                importGeoPackageTable(table, from: package)
                            } label: {
                                Label(table, systemImage: "tablecells")
                            }
                        }
                    }
                }
                .navigationTitle("GeoPackage layers")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { pendingGeoPackage = nil }
                    }
                }
            }
        }
        .sheet(item: $pendingFileGeodatabase) { geodatabase in
            NavigationStack {
                List {
                    Section {
                        Text(geodatabase.displayName).font(.headline)
                        Text("Choose a feature class to load as a vector layer.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Section("Feature classes") {
                        ForEach(geodatabase.layers, id: \.self) { layerName in
                            Button {
                                importFileGeodatabaseLayer(layerName, from: geodatabase)
                            } label: {
                                Label(layerName, systemImage: "tablecells")
                            }
                        }
                    }
                }
                .navigationTitle("File Geodatabase")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { pendingFileGeodatabase = nil }
                    }
                }
            }
        }
        .sheet(isPresented: $showRasterPreview) {
            if let layerID = rasterPreviewLayerID,
               let raster = layers.first(where: { $0.id == layerID })?.raster {
                RasterPreviewView(
                    layerName: layers.first(where: { $0.id == layerID })?.name ?? "Raster layer",
                    raster: raster
                )
            } else {
                ContentUnavailableView("Raster unavailable", systemImage: "photo")
            }
        }
        .sheet(isPresented: $showXYZBasemap) {
            if let provider = selectedXYZProvider {
                XYZBasemapView(
                    provider: provider,
                    initialCoordinate: currentMapCoordinate,
                    initialZoom: currentMapZoom
                )
            } else {
                ContentUnavailableView("Basemap unavailable", systemImage: "map")
            }
        }
        .sheet(isPresented: $showCoordinateTransform) {
            CoordinateTransformToolView(
                latitude: currentMapCoordinate.latitude,
                longitude: currentMapCoordinate.longitude
            )
        }
        .sheet(isPresented: $showOfflineBasemap) {
            if let layerID = offlineBasemapLayerID,
               let url = layers.first(where: { $0.id == layerID })?.sourceURL {
                OfflineMBTilesMapView(layerName: layers.first(where: { $0.id == layerID })?.name ?? "Offline map", url: url)
            } else {
                ContentUnavailableView("Offline basemap unavailable", systemImage: "map")
            }
        }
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

            Section("Placemarks") {
                if placemarks.isEmpty {
                    Text("No saved placemarks")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(placemarks) { placemark in
                    HStack(spacing: 8) {
                        Button {
                            zoomToPlacemark(placemark)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(placemark.name, systemImage: "mappin")
                                    .lineLimit(1)
                                Text(String(format: "%.5f, %.5f", placemark.latitude, placemark.longitude))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 4)
                        Menu {
                            Button {
                                zoomToPlacemark(placemark)
                            } label: {
                                Label("Zoom to placemark", systemImage: "viewfinder")
                            }
                            Button(role: .destructive) {
                                deletePlacemark(placemark)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Workspace") {
                Label("Add data", systemImage: "plus.circle")
                    .contentShape(Rectangle())
                    .onTapGesture { isImportingData = true }
                Label("Open project", systemImage: "folder")
                    .contentShape(Rectangle())
                    .onTapGesture { isOpeningProject = true }
                Label("Coordinate system", systemImage: "globe")
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showLayerProperties) {
            if let layerID = propertiesLayerID,
               let index = layers.firstIndex(where: { $0.id == layerID }) {
                LayerPropertiesView(layer: $layers[index])
            } else {
                ContentUnavailableView("Layer unavailable", systemImage: "square.3.layers.3d")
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
                Text(layerDetail(layer))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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

            Menu {
                Button {
                    zoomToLayer(layer)
                } label: {
                    Label("Zoom to layer", systemImage: "viewfinder")
                }
                Button {
                    propertiesLayerID = layer.id
                    showLayerProperties = true
                } label: {
                    Label("Properties", systemImage: "slider.horizontal.3")
                }
                if !layer.features.isEmpty {
                    Button {
                        selectedLayerID = layer.id
                        attributeLayerID = layer.id
                        showAttributeTable = true
                    } label: {
                        Label("Attribute table", systemImage: "tablecells")
                    }
                }
                if layer.raster != nil {
                    Button {
                        rasterPreviewLayerID = layer.id
                        showRasterPreview = true
                    } label: {
                        Label("Preview raster", systemImage: "photo")
                    }
                }
                if layer.kind == .basemap, layer.sourceURL?.pathExtension.lowercased() == "mbtiles" {
                    Button {
                        offlineBasemapLayerID = layer.id
                        showOfflineBasemap = true
                    } label: {
                        Label("Open offline map", systemImage: "map")
                    }
                }
                Button(role: .destructive) {
                    removeLayer(layer)
                } label: {
                    Label("Remove layer", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 28)
            }
            .accessibilityLabel("More options for \(layer.name)")
        }
        .padding(.vertical, 3)
    }

    private func layerDetail(_ layer: MapLayer) -> String {
        if layer.kind == .vector && !layer.features.isEmpty {
            return "Vector • \(layer.features.count) features • \(layer.crs)"
        }
        if layer.kind == .raster, layer.raster != nil {
            return "Raster • GDAL loaded • EPSG:3857 cache"
        }
        if layer.kind == .basemap {
            return "Offline MBTiles • local tile database"
        }
        return layer.sourceURL == nil ? layer.kind.rawValue : "\(layer.kind.rawValue) • local file"
    }

    private var workspace: some View {
        VStack(spacing: 0) {
            tabBar
            ZStack(alignment: .bottomLeading) {
                MapReader { proxy in
                    Map(position: $cameraPosition) {
                        ForEach(layers.filter({ $0.isVisible && $0.kind == .raster && rasterMapImages[$0.id] != nil })) { layer in
                            if let rasterImage = rasterMapImages[layer.id] {
                                let geographic = geographicBounds(rasterImage.bounds)
                                let northWestPoint = proxy.convert(geographic.northWest, to: .local)
                                let southEastPoint = proxy.convert(geographic.southEast, to: .local)
                                let centerPoint = proxy.convert(geographic.center, to: .local)
                                if let northWestPoint, let southEastPoint, let centerPoint {
                                    let width = abs(southEastPoint.x - northWestPoint.x)
                                    let height = abs(southEastPoint.y - northWestPoint.y)
                                    let offset = CGPoint(
                                        x: (northWestPoint.x + southEastPoint.x) / 2 - centerPoint.x,
                                        y: (northWestPoint.y + southEastPoint.y) / 2 - centerPoint.y
                                    )
                                    Annotation(layer.name, coordinate: geographic.center, anchor: .center) {
                                        Image(decorative: rasterImage.image, scale: 1)
                                            .resizable()
                                            .interpolation(.none)
                                            .frame(width: max(1, width), height: max(1, height))
                                            .opacity(layer.rasterOpacity)
                                            .offset(x: offset.x, y: offset.y)
                                            .allowsHitTesting(false)
                                    }
                                }
                            }
                        }

                        ForEach(placemarks) { placemark in
                            Marker(
                                placemark.name,
                                coordinate: CLLocationCoordinate2D(
                                    latitude: placemark.latitude,
                                    longitude: placemark.longitude
                                )
                            )
                            .tint(.red)
                        }

                        ForEach(layers.filter({ $0.isVisible && $0.kind == .vector })) { layer in
                            ForEach(layer.features) { feature in
                                if let geometry = feature.geometry {
                                    ForEach(Array(geometry.pointCoordinates.enumerated()), id: \.offset) { _, coordinate in
                                        Marker(feature.displayName, coordinate: coordinate)
                                            .tint(layer.color)
                                    }
                                    ForEach(Array(geometry.lineCoordinateGroups.enumerated()), id: \.offset) { _, coordinates in
                                        MapPolyline(coordinates: coordinates)
                                            .stroke(layer.color, lineWidth: 2.5)
                                    }
                                    ForEach(Array(geometry.polygonCoordinateGroups.enumerated()), id: \.offset) { _, coordinates in
                                        MapPolygon(coordinates: coordinates)
                                            .foregroundStyle(layer.color.opacity(0.22))
                                    }
                                }
                            }
                        }
                    }
                    .mapStyle(selectedBasemap.style)
                    .mapControls {
                        MapCompass()
                        MapScaleView()
                        MapUserLocationButton()
                        MapPitchToggle()
                    }
                    .onTapGesture { screenPoint in
                        handleMapTap(screenPoint, proxy: proxy)
                    }
                    .onMapCameraChange(frequency: .continuous) { context in
                        currentMapCoordinate = context.region.center
                        let latitudeSpan = max(context.region.span.latitudeDelta, 0.001)
                        currentMapZoom = log2(180.0 / latitudeSpan)
                    }
                }

                basemapMenu
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(12)

                VStack(alignment: .leading, spacing: 5) {
                    Label("aGIS map workspace", systemImage: "map")
                        .font(.caption.weight(.semibold))
                    Text(String(format: "Lat %.5f   Lon %.5f", currentMapCoordinate.latitude, currentMapCoordinate.longitude))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(mapStatusText)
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
        .task {
            await loadRasterMapImages()
        }
        .onChange(of: layers.map(\.id)) { _, ids in
            rasterMapImages = rasterMapImages.filter { ids.contains($0.key) }
            Task { await loadRasterMapImages() }
        }
    }

    @MainActor
    private func loadRasterMapImages() async {
        for layer in layers where layer.kind == .raster && rasterMapImages[layer.id] == nil {
            guard let raster = layer.raster else { continue }
            let bounds = raster.bounds
            let widthSpan = max(1, bounds.maxX - bounds.minX)
            let heightSpan = max(1, bounds.maxY - bounds.minY)
            let aspect = widthSpan / heightSpan
            let maxDimension = 1536
            let outputWidth = aspect >= 1
                ? maxDimension
                : max(128, Int(Double(maxDimension) * aspect))
            let outputHeight = aspect >= 1
                ? max(128, Int(Double(maxDimension) / aspect))
                : maxDimension
            let reference = RasterMapReference(raster: raster)
            let rendered = await Task.detached(priority: .utility) {
                reference.raster.readImage(
                    minX: bounds.minX,
                    maxX: bounds.maxX,
                    minY: bounds.minY,
                    maxY: bounds.maxY,
                    outW: outputWidth,
                    outH: outputHeight
                )
            }.value
            if let rendered {
                rasterMapImages[layer.id] = RasterMapImage(
                    image: rendered.image,
                    bounds: rendered.bounds
                )
            }
        }
    }

    private func geographicBounds(_ bounds: MercatorBounds) -> RasterGeographicBounds {
        func coordinate(x: Double, y: Double) -> CLLocationCoordinate2D {
            let radius = 6_378_137.0
            let longitude = x / radius * 180 / .pi
            let latitude = (2 * atan(exp(y / radius)) - .pi / 2) * 180 / .pi
            return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
        let northWest = coordinate(x: bounds.minX, y: bounds.maxY)
        let southEast = coordinate(x: bounds.maxX, y: bounds.minY)
        let center = coordinate(
            x: (bounds.minX + bounds.maxX) / 2,
            y: (bounds.minY + bounds.maxY) / 2
        )
        return RasterGeographicBounds(northWest: northWest, southEast: southEast, center: center)
    }

    private var basemapMenu: some View {
        Menu {
            Section("Apple Maps") {
                ForEach(GISBasemap.allCases) { option in
                    Button {
                        selectedBasemap = option
                    } label: {
                        if selectedBasemap == option {
                            Label(option.rawValue, systemImage: "checkmark")
                        } else {
                            Text(option.rawValue)
                        }
                    }
                }
            }
            Section("XYZ tile providers") {
                ForEach(XYZBasemapProvider.allCases) { provider in
                    Button {
                        selectedXYZProvider = provider
                        showXYZBasemap = true
                    } label: {
                        Label(provider.rawValue, systemImage: "map")
                    }
                }
            }
        } label: {
            Label(selectedBasemap.rawValue, systemImage: "square.3.layers.3d")
                .font(.caption.weight(.semibold))
                .padding(9)
                .background(.regularMaterial, in: Capsule())
        }
        .accessibilityLabel("Choose basemap")
    }

    private var mapStatusText: String {
        if let geometryType = digitizingGeometryType {
            if geometryType == "Point" {
                return "Digitizing Point layer: tap the map to add point features."
            }
            return "Digitizing \(geometryType): tap the map to add vertices (\(sketchCoordinates.count) collected), then choose Finish sketch."
        }
        let count = layers.reduce(0) { $0 + $1.features.count }
        if count > 0 {
            return "\(count) GeoJSON/KML feature(s) loaded and drawn. Other GIS formats are stored in the workspace pending native GDAL/PROJ integration."
        }
        return "Open a project or add data. GeoJSON and basic KML vector features can currently be parsed and drawn; full GDAL raster and vector support is still under development."
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tabs, id: \.self) { tab in
                    Button {
                        selectedTab = tab
                        if tab == "Analysis" {
                            showGeoprocessing = true
                        } else if tab == "Imagery" {
                            showRasterAnalysis = true
                        } else if tab == "Edit" {
                            showFeatureEditor = true
                        } else if tab == "Layout" {
                            showLayoutTool = true
                        } else if tab != "Map" {
                            alertMessage = "\(tab) workspace is being connected to the GIS engine."
                        }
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

    private func startDigitizing(_ geometryType: String) {
        recordUndo()
        let layer = MapLayer(
            name: "\(geometryType) Layer",
            kind: .vector,
            color: .purple
        )
        layers.insert(layer, at: 0)
        selectedLayerID = layer.id
        digitizingLayerID = layer.id
        digitizingGeometryType = geometryType
        sketchCoordinates = []
    }

    private func handleMapTap(_ point: CGPoint, proxy: MapProxy) {
        guard let geometryType = digitizingGeometryType,
              let coordinate = proxy.convert(point, from: .local) else { return }

        let snapped = isSnappingEnabled ? snappedCoordinate(coordinate, toleranceMeters: 15) : coordinate
        if geometryType == "Point" {
            let geometry = GeoJSONGeometry(
                type: "Point",
                coordinates: .array([.number(snapped.longitude), .number(snapped.latitude)])
            )
            appendDigitizedFeature(geometry)
        } else {
            sketchCoordinates.append(snapped)
        }
    }

    private func finishDigitizing() {
        guard let geometryType = digitizingGeometryType else { return }
        guard geometryType != "Point" else {
            cancelDigitizing()
            return
        }
        let minimumVertices = geometryType == "Polygon" ? 3 : 2
        guard sketchCoordinates.count >= minimumVertices else {
            alertMessage = "Add at least \(minimumVertices) map vertices before finishing this \(geometryType) sketch."
            return
        }

        let positions = sketchCoordinates.map { coordinate in
            JSONValue.array([.number(coordinate.longitude), .number(coordinate.latitude)])
        }
        let geometry: GeoJSONGeometry
        if geometryType == "Polygon" {
            var ring = positions
            if let first = ring.first, ring.last != first {
                ring.append(first)
            }
            geometry = GeoJSONGeometry(type: "Polygon", coordinates: .array([.array(ring)]))
        } else {
            geometry = GeoJSONGeometry(type: "LineString", coordinates: .array(positions))
        }
        appendDigitizedFeature(geometry)
        cancelDigitizing()
        alertMessage = "\(geometryType) feature added to the active vector layer."
    }

    private func appendDigitizedFeature(_ geometry: GeoJSONGeometry) {
        recordUndo()
        guard let layerID = digitizingLayerID,
              let index = layers.firstIndex(where: { $0.id == layerID }) else { return }
        let nextNumber = layers[index].features.count + 1
        let feature = GeoJSONFeature(
            geometry: geometry,
            properties: ["name": .string("\(geometry.type) \(nextNumber)")]
        )
        layers[index].features.append(feature)
        selectedLayerID = layerID
    }

    private func undoSketchVertex() {
        guard !sketchCoordinates.isEmpty else { return }
        sketchCoordinates.removeLast()
    }

    private func snappedCoordinate(
        _ candidate: CLLocationCoordinate2D,
        toleranceMeters: Double
    ) -> CLLocationCoordinate2D {
        let vertices = layers
            .filter { $0.isVisible && $0.id != digitizingLayerID && $0.kind == .vector }
            .flatMap { layer in
                layer.features.compactMap(\.geometry).flatMap { geometry in
                    geometry.pointCoordinates
                        + geometry.lineCoordinateGroups.flatMap { $0 }
                        + geometry.polygonCoordinateGroups.flatMap { $0 }
                }
            }
        var nearest: CLLocationCoordinate2D?
        var nearestDistance = toleranceMeters
        for vertex in vertices {
            let distance = coordinateDistanceMeters(candidate, vertex)
            if distance <= nearestDistance {
                nearest = vertex
                nearestDistance = distance
            }
        }
        return nearest ?? candidate
    }

    private func coordinateDistanceMeters(_ first: CLLocationCoordinate2D, _ second: CLLocationCoordinate2D) -> Double {
        let radius = 6_371_000.0
        let lat1 = first.latitude * .pi / 180
        let lat2 = second.latitude * .pi / 180
        let dLat = (second.latitude - first.latitude) * .pi / 180
        let dLon = (second.longitude - first.longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * radius * asin(min(1, sqrt(a)))
    }

    private func recordUndo() {
        undoStack.append(layers)
        if undoStack.count > 30 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(layers)
        layers = previous
        if let selectedLayerID, !layers.contains(where: { $0.id == selectedLayerID }) {
            self.selectedLayerID = layers.first?.id
        }
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(layers)
        layers = next
        if let selectedLayerID, !layers.contains(where: { $0.id == selectedLayerID }) {
            self.selectedLayerID = layers.first?.id
        }
    }

    private func cancelDigitizing() {
        digitizingGeometryType = nil
        digitizingLayerID = nil
        sketchCoordinates = []
    }

    private func handleDataImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            alertMessage = "Could not open the selected files: \(error.localizedDescription)"
        case .success(let urls):
            Task { @MainActor in
                await importFiles(urls)
            }
        }
    }

    private func importFiles(_ urls: [URL]) async {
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
            var parsedVectorFileCount = 0
            var parsedRasterFileCount = 0
            var pendingTableCount = 0
            var failures: [String] = []
            var handledPaths = Set<String>()

            let selectedShapefiles = urls.filter { $0.pathExtension.lowercased() == "shp" }

            for sourceURL in urls {
                let sourcePath = sourceURL.standardizedFileURL.path
                if handledPaths.contains(sourcePath) { continue }

                let ext = sourceURL.pathExtension.lowercased()
                let sourceStem = sourceURL.deletingPathExtension().lastPathComponent.lowercased()
                let parentPath = sourceURL.deletingLastPathComponent().standardizedFileURL.path
                let isFileGeodatabase = ext == "gdb"
                    || (sourceURL.hasDirectoryPath && sourceURL.lastPathComponent.lowercased().hasSuffix(".gdb"))
                if isFileGeodatabase {
                    let hasAccess = sourceURL.startAccessingSecurityScopedResource()
                    defer { if hasAccess { sourceURL.stopAccessingSecurityScopedResource() } }
                    let destination = importFolder.appendingPathComponent(
                        "FileGDB_\(UUID().uuidString.prefix(8))_\(sourceURL.lastPathComponent)",
                        isDirectory: true
                    )
                    do {
                        try fileManager.copyItem(at: sourceURL, to: destination)
                        let featureClasses = try GISVectorIOService.fileGDBLayers(in: destination)
                        pendingFileGeodatabase = PendingFileGeodatabase(
                            url: destination,
                            displayName: sourceURL.lastPathComponent,
                            layers: featureClasses
                        )
                        importedCount += 1
                    } catch {
                        failures.append("\(sourceURL.lastPathComponent): \(error.localizedDescription)")
                    }
                    continue
                }

                // A Shapefile is a multi-file dataset. Select its matching sidecars
                // (SHP/DBF and optional SHX/PRJ/CPG) together in the Files picker.
                if ["dbf", "shx", "prj", "cpg"].contains(ext),
                   selectedShapefiles.contains(where: {
                       $0.deletingLastPathComponent().standardizedFileURL.path == parentPath
                           && $0.deletingPathExtension().lastPathComponent.lowercased() == sourceStem
                   }) {
                    handledPaths.insert(sourcePath)
                    continue
                }

                if ext == "zip" {
                    let hasAccess = sourceURL.startAccessingSecurityScopedResource()
                    defer { if hasAccess { sourceURL.stopAccessingSecurityScopedResource() } }

                    let archiveCopy = importFolder.appendingPathComponent(
                        "\(UUID().uuidString.prefix(8))_\(sourceURL.lastPathComponent)"
                    )
                    do {
                        try fileManager.copyItem(at: sourceURL, to: archiveCopy)
                        let shapefileURL = try extractShapefileArchive(
                            archiveCopy,
                            into: importFolder
                        )
                        let features = try GISVectorIOService.readShapefile(from: shapefileURL)
                        let layer = MapLayer(
                            name: shapefileURL.deletingPathExtension().lastPathComponent,
                            kind: .vector,
                            color: color(for: .vector),
                            sourceURL: shapefileURL,
                            features: features,
                            crs: "EPSG:4326"
                        )
                        layers.insert(layer, at: 0)
                        selectedLayerID = layer.id
                        importedCount += 1
                        parsedVectorFileCount += 1
                        zoomToLayer(layer)
                    } catch {
                        failures.append("\(sourceURL.lastPathComponent): \(error.localizedDescription)")
                    }
                    continue
                }

                if ext == "shp" {
                    let companions = urls.filter { candidate in
                        let candidateExt = candidate.pathExtension.lowercased()
                        return candidate.deletingLastPathComponent().standardizedFileURL.path == parentPath
                            && candidate.deletingPathExtension().lastPathComponent.lowercased() == sourceStem
                            && ["shp", "dbf", "shx", "prj", "cpg"].contains(candidateExt)
                    }
                    let bundleFolder = importFolder.appendingPathComponent(
                        "Shapefile_\(UUID().uuidString.prefix(8))",
                        isDirectory: true
                    )
                    try fileManager.createDirectory(at: bundleFolder, withIntermediateDirectories: true)
                    var copiedShapefileURL: URL?

                    for componentURL in companions {
                        let hasAccess = componentURL.startAccessingSecurityScopedResource()
                        defer {
                            if hasAccess { componentURL.stopAccessingSecurityScopedResource() }
                        }
                        let copiedURL = bundleFolder.appendingPathComponent(componentURL.lastPathComponent)
                        try fileManager.copyItem(at: componentURL, to: copiedURL)
                        handledPaths.insert(componentURL.standardizedFileURL.path)
                        if componentURL.pathExtension.lowercased() == "shp" {
                            copiedShapefileURL = copiedURL
                        }
                    }

                    guard let copiedShapefileURL else {
                        failures.append("\(sourceURL.lastPathComponent): the .shp component was not copied.")
                        continue
                    }

                    do {
                        let features = try GISVectorIOService.readShapefile(from: copiedShapefileURL)
                        let layer = MapLayer(
                            name: sourceURL.deletingPathExtension().lastPathComponent,
                            kind: .vector,
                            color: color(for: .vector),
                            sourceURL: copiedShapefileURL,
                            features: features,
                            crs: "EPSG:4326"
                        )
                        layers.insert(layer, at: 0)
                        selectedLayerID = layer.id
                        importedCount += 1
                        parsedVectorFileCount += 1
                        zoomToLayer(layer)
                    } catch {
                        failures.append("\(sourceURL.lastPathComponent): \(error.localizedDescription)")
                    }
                    continue
                }

                let hasAccess = sourceURL.startAccessingSecurityScopedResource()
                defer {
                    if hasAccess { sourceURL.stopAccessingSecurityScopedResource() }
                }

                let destination = importFolder.appendingPathComponent(
                    "\(UUID().uuidString.prefix(8))_\(sourceURL.lastPathComponent)"
                )
                try fileManager.copyItem(at: sourceURL, to: destination)

                let kind = LayerKind.from(fileExtension: destination.pathExtension)
                var features: [GeoJSONFeature] = []
                var raster: GDALRaster?
                var rasterCacheURL: URL?
                var shouldAddFileLayer = true

                if ["geojson", "json"].contains(ext) {
                    do {
                        features = try GeoJSONService.decode(Data(contentsOf: destination)).features
                        parsedVectorFileCount += 1
                    } catch {
                        failures.append("\(sourceURL.lastPathComponent): \(error.localizedDescription)")
                    }
                } else if ext == "kml" {
                    do {
                        features = try KMLService.decode(Data(contentsOf: destination))
                        parsedVectorFileCount += 1
                    } catch {
                        failures.append("\(sourceURL.lastPathComponent): \(error.localizedDescription)")
                    }
                } else if ext == "kmz" {
                    do {
                        features = try KMZService.decode(from: destination)
                        parsedVectorFileCount += 1
                    } catch {
                        failures.append("\(sourceURL.lastPathComponent): \(error.localizedDescription)")
                    }
                } else if ext == "gpkg" {
                    do {
                        let tables = try await GISVectorIOService.geopackageFeatureTables(in: destination)
                        if tables.count == 1, let table = tables.first {
                            features = try GISVectorIOService.readGeoPackage(from: destination, table: table)
                            parsedVectorFileCount += 1
                        } else {
                            pendingGeoPackage = PendingGeoPackage(
                                url: destination,
                                displayName: sourceURL.lastPathComponent,
                                tables: tables
                            )
                            pendingTableCount += 1
                            shouldAddFileLayer = false
                        }
                    } catch {
                        failures.append("\(sourceURL.lastPathComponent): \(error.localizedDescription)")
                    }
                } else if ["tif", "tiff"].contains(ext) {
                    do {
                        let rasterCacheFolder = importFolder.appendingPathComponent("RasterCache", isDirectory: true)
                        try fileManager.createDirectory(at: rasterCacheFolder, withIntermediateDirectories: true)
                        let cacheURL = rasterCacheFolder.appendingPathComponent(
                            "\(UUID().uuidString)_3857.tif"
                        )
                        guard let loadedRaster = await GDALRaster.load(
                            from: destination,
                            cacheTo: cacheURL
                        ) else {
                            throw NSError(
                                domain: "aGIS.GDAL",
                                code: 1,
                                userInfo: [NSLocalizedDescriptionKey: "GDAL could not open or reproject this raster."]
                            )
                        }
                        raster = loadedRaster
                        rasterCacheURL = cacheURL
                        parsedRasterFileCount += 1
                    } catch {
                        failures.append("\(sourceURL.lastPathComponent): \(error.localizedDescription)")
                    }
                }

                if shouldAddFileLayer {
                    let layer = MapLayer(
                        name: sourceURL.deletingPathExtension().lastPathComponent,
                        kind: kind,
                        color: color(for: kind),
                        sourceURL: destination,
                        features: features,
                        crs: raster == nil ? "EPSG:4326" : "EPSG:3857",
                        raster: raster,
                        rasterCacheURL: rasterCacheURL
                    )
                    layers.insert(layer, at: 0)
                    selectedLayerID = layer.id
                    importedCount += 1
                    if !features.isEmpty { zoomToLayer(layer) }
                } else {
                    importedCount += 1
                }
            }

            var message = "Imported \(importedCount) dataset(s). \(parsedVectorFileCount) vector dataset(s) decoded; \(parsedRasterFileCount) GeoTIFF raster(s) loaded by GDAL and ready for preview."
            if pendingTableCount > 0 {
                message += " Choose the GeoPackage feature table(s) in the open table selector."
            }
            if !failures.isEmpty {
                message += "\n\nSome files could not be read:\n" + failures.joined(separator: "\n")
            }
            if pendingTableCount == 0 || !failures.isEmpty {
                alertMessage = message
            }
        } catch {
            alertMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    private func importFileGeodatabaseLayer(_ layerName: String, from geodatabase: PendingFileGeodatabase) {
        do {
            recordUndo()
            let features = try GISVectorIOService.readFileGDBLayer(from: geodatabase.url, layerName: layerName)
            let layer = MapLayer(
                name: "\(geodatabase.displayName) • \(layerName)",
                kind: .vector,
                color: color(for: .vector),
                sourceURL: geodatabase.url,
                features: features,
                crs: "EPSG:4326"
            )
            layers.insert(layer, at: 0)
            selectedLayerID = layer.id
            zoomToLayer(layer)
        } catch {
            alertMessage = "Could not read File Geodatabase layer '\(layerName)': \(error.localizedDescription)"
        }
    }

    private func extractShapefileArchive(_ archiveURL: URL, into importFolder: URL) throws -> URL {
        enum ArchiveError: LocalizedError {
            case noShapefile
            case multipleShapefiles
            case unsafePath
            case incompleteBundle

            var errorDescription: String? {
                switch self {
                case .noShapefile: return "The ZIP archive does not contain a Shapefile (.shp)."
                case .multipleShapefiles: return "The ZIP contains multiple Shapefiles. Extract it and import the intended .shp file with its sidecars."
                case .unsafePath: return "The ZIP contains an unsafe archive path."
                case .incompleteBundle: return "The ZIP does not contain a readable Shapefile bundle."
                }
            }
        }

        let archive = try Archive(url: archiveURL, accessMode: .read)
        let shapeEntries = archive.filter {
            $0.type == .file && URL(fileURLWithPath: $0.path).pathExtension.lowercased() == "shp"
        }
        guard !shapeEntries.isEmpty else { throw ArchiveError.noShapefile }
        guard shapeEntries.count == 1, let shapeEntry = shapeEntries.first else {
            throw ArchiveError.multipleShapefiles
        }

        let pathComponents = shapeEntry.path.split(separator: "/").map(String.init)
        guard !shapeEntry.path.hasPrefix("/"),
              !shapeEntry.path.contains("\\"),
              !pathComponents.isEmpty,
              !pathComponents.contains(".."),
              !pathComponents.contains(".") else {
            throw ArchiveError.unsafePath
        }

        let stem = URL(fileURLWithPath: shapeEntry.path)
            .deletingPathExtension()
            .lastPathComponent
            .lowercased()
        let parent = Array(pathComponents.dropLast())
        let sidecarExtensions: Set<String> = ["shp", "shx", "dbf", "prj", "cpg"]
        let destinationRoot = importFolder.appendingPathComponent(
            "ShapefileZIP_\(UUID().uuidString.prefix(8))",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: destinationRoot,
            withIntermediateDirectories: true
        )

        var extractedShape: URL?
        for entry in archive where entry.type == .file {
            let components = entry.path.split(separator: "/").map(String.init)
            guard !entry.path.hasPrefix("/"),
                  !entry.path.contains("\\"),
                  !components.isEmpty,
                  !components.contains(".."),
                  !components.contains(".") else {
                throw ArchiveError.unsafePath
            }

            let entryURL = URL(fileURLWithPath: entry.path)
            let extensionName = entryURL.pathExtension.lowercased()
            let entryStem = entryURL.deletingPathExtension().lastPathComponent.lowercased()
            let entryParent = Array(components.dropLast())
            guard entryParent == parent,
                  entryStem == stem,
                  sidecarExtensions.contains(extensionName) else { continue }

            let destination = components.reduce(destinationRoot) {
                $0.appendingPathComponent($1, isDirectory: false)
            }
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            _ = try archive.extract(entry, to: destination)
            if extensionName == "shp" { extractedShape = destination }
        }

        guard let extractedShape else { throw ArchiveError.incompleteBundle }
        return extractedShape
    }

    private func importGeoPackageTable(_ table: String, from package: PendingGeoPackage) {
        do {
            recordUndo()
            let features = try GISVectorIOService.readGeoPackage(from: package.url, table: table)
            let layer = MapLayer(
                name: "\(package.displayName) • \(table)",
                kind: .vector,
                color: color(for: .vector),
                sourceURL: package.url,
                features: features,
                crs: "EPSG:4326"
            )
            layers.insert(layer, at: 0)
            selectedLayerID = layer.id
            zoomToLayer(layer)
        } catch {
            alertMessage = "Could not read GeoPackage table '\(table)': \(error.localizedDescription)"
        }
    }

    private func handleProjectOpen(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            alertMessage = "Could not open project: \(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            Task { await openProject(at: url) }
        }
    }

    @MainActor
    private func openProject(at url: URL) async {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        do {
            let decoded = try GISProjectBundleService.decode(Data(contentsOf: url))
            let project = decoded.project
            var restoredLayers: [MapLayer] = []

            for item in project.layers {
                let kind = LayerKind(rawValue: item.kind) ?? .unknown
                let sourceURL = GISProjectBundleService.resolve(item.sourceRelativePath, under: decoded.dataDirectory)
                let cacheURL = GISProjectBundleService.resolve(item.rasterCacheRelativePath, under: decoded.dataDirectory)
                var raster: GDALRaster?
                if kind == .raster {
                    if let cacheURL {
                        raster = await GDALRaster.open(warped: cacheURL)
                    }
                    if raster == nil, let sourceURL, let cacheURL {
                        raster = await GDALRaster.load(from: sourceURL, cacheTo: cacheURL)
                    }
                }
                restoredLayers.append(MapLayer(
                    id: UUID(uuidString: item.id) ?? UUID(),
                    name: item.name,
                    kind: kind,
                    isVisible: item.visible,
                    color: color(for: kind),
                    sourceURL: sourceURL,
                    features: item.features,
                    crs: item.crs,
                    raster: raster,
                    rasterCacheURL: cacheURL,
                    rasterOpacity: item.rasterOpacity ?? 0.78
                ))
            }

            layers = restoredLayers
            placemarks = project.mapView.placemarks
            undoStack.removeAll()
            redoStack.removeAll()
            selectedLayerID = project.activeLayerID.flatMap(UUID.init(uuidString:))
            currentMapCoordinate = CLLocationCoordinate2D(
                latitude: project.mapView.latitude,
                longitude: project.mapView.longitude
            )
            currentMapZoom = project.mapView.zoom
            selectedBasemap = GISBasemap(rawValue: project.mapView.basemap) ?? .standard
            cameraPosition = .region(MKCoordinateRegion(
                center: currentMapCoordinate,
                span: MKCoordinateSpan(
                    latitudeDelta: max(0.001, 180 / pow(2, project.mapView.zoom)),
                    longitudeDelta: max(0.001, 360 / pow(2, project.mapView.zoom))
                )
            ))
            alertMessage = "Opened aGIS project: \(project.name). Embedded vector and raster source data has been restored."
        } catch {
            alertMessage = "Project could not be opened: \(error.localizedDescription)"
        }
    }

    private func handleProjectSave(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            alertMessage = "Project saved: \(url.lastPathComponent)"
        case .failure(let error):
            alertMessage = "Project save failed: \(error.localizedDescription)"
        }
    }

    private var selectedLayer: MapLayer? {
        guard let selectedLayerID else { return layers.first }
        return layers.first(where: { $0.id == selectedLayerID })
    }

    private func prepareGeoJSONExport() {
        guard let layer = selectedLayer else { return }
        do {
            geoJSONExportData = try GeoJSONService.encode(layer.features)
            geoJSONExportFilename = "\(layer.name.replacingOccurrences(of: " ", with: "_")).geojson"
            isExportingGeoJSON = true
        } catch {
            alertMessage = "GeoJSON export failed: \(error.localizedDescription)"
        }
    }

    private func handleGeoJSONSave(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            alertMessage = "GeoJSON exported: \(url.lastPathComponent)"
        case .failure(let error):
            alertMessage = "GeoJSON export failed: \(error.localizedDescription)"
        }
    }

    private func prepareKMLExport() {
        guard let layer = selectedLayer else { return }
        do {
            kmlExportData = try KMLService.encode(layer.features)
            kmlExportFilename = "\(layer.name.replacingOccurrences(of: " ", with: "_")).kml"
            isExportingKML = true
        } catch {
            alertMessage = "KML export failed: \(error.localizedDescription)"
        }
    }

    private func handleKMLSave(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            alertMessage = "KML exported: \(url.lastPathComponent)."
        case .failure(let error):
            alertMessage = "KML export failed: \(error.localizedDescription)"
        }
    }

    private func prepareKMZExport() {
        guard let layer = selectedLayer else { return }
        do {
            kmzExportData = try KMZService.encode(layer.features)
            kmzExportFilename = "\(layer.name.replacingOccurrences(of: " ", with: "_")).kmz"
            isExportingKMZ = true
        } catch {
            alertMessage = "KMZ export failed: \(error.localizedDescription)"
        }
    }

    private func handleKMZSave(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url): alertMessage = "KMZ exported: \(url.lastPathComponent)"
        case .failure(let error): alertMessage = "KMZ export failed: \(error.localizedDescription)"
        }
    }

    private func prepareShapefileExport() {
        guard let layer = selectedLayer else { return }
        let features = layer.features
        let name = layer.name
        Task {
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try GISVectorIOService.shapefileArchive(features: features, layerName: name)
                }.value
                shapefileExportData = data
                shapefileExportFilename = "\(name.replacingOccurrences(of: " ", with: "_")).zip"
                isExportingShapefile = true
            } catch {
                alertMessage = "Shapefile export failed: \(error.localizedDescription)"
            }
        }
    }

    private func handleShapefileSave(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url): alertMessage = "Shapefile bundle exported: \(url.lastPathComponent)"
        case .failure(let error): alertMessage = "Shapefile export failed: \(error.localizedDescription)"
        }
    }

    private func prepareGeoPackageExport() {
        guard let layer = selectedLayer else { return }
        let features = layer.features
        let name = layer.name
        Task {
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try GISVectorIOService.geoPackageData(features: features, layerName: name)
                }.value
                geoPackageExportData = data
                geoPackageExportFilename = "\(name.replacingOccurrences(of: " ", with: "_")).gpkg"
                isExportingGeoPackage = true
            } catch {
                alertMessage = "GeoPackage export failed: \(error.localizedDescription)"
            }
        }
    }

    private func handleGeoPackageSave(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url): alertMessage = "GeoPackage exported: \(url.lastPathComponent)"
        case .failure(let error): alertMessage = "GeoPackage export failed: \(error.localizedDescription)"
        }
    }

    private func makeProject() -> GISProject {
        GISProject(
            name: "aGIS Project",
            layers: layers.map { layer in
                GISProjectLayer(
                    id: layer.id.uuidString,
                    name: layer.name,
                    kind: layer.kind.rawValue,
                    visible: layer.isVisible,
                    colorHex: "",
                    features: layer.features,
                    sourceFilename: layer.sourceURL?.lastPathComponent,
                    crs: layer.crs,
                    sourceRelativePath: layer.sourceURL.map { url in
                        "Data/\(layer.id.uuidString)/source/\(url.lastPathComponent)"
                    },
                    rasterCacheRelativePath: layer.rasterCacheURL.map { url in
                        "Data/\(layer.id.uuidString)/cache/\(url.lastPathComponent)"
                    },
                    rasterOpacity: layer.rasterOpacity
                )
            },
            activeLayerID: selectedLayerID?.uuidString,
            mapView: GISMapView(
                latitude: currentMapCoordinate.latitude,
                longitude: currentMapCoordinate.longitude,
                zoom: currentMapZoom,
                basemap: selectedBasemap.rawValue,
                placemarks: placemarks
            )
        )
    }

    private func firstCoordinate(in features: [GeoJSONFeature]) -> CLLocationCoordinate2D? {
        for feature in features {
            guard let geometry = feature.geometry else { continue }
            if let point = geometry.pointCoordinates.first { return point }
            if let line = geometry.lineCoordinateGroups.first?.first { return line }
            if let polygon = geometry.polygonCoordinateGroups.first?.first { return polygon }
        }
        return nil
    }

    private func color(for kind: LayerKind) -> Color {
        switch kind {
        case .raster: return .green
        case .vector: return .orange
        case .basemap: return .blue
        case .unknown: return .secondary
        }
    }

    private func addPlacemarkAtMapCenter() {
        let number = placemarks.count + 1
        let placemark = GISPlacemark(
            name: "Placemark \(number)",
            latitude: currentMapCoordinate.latitude,
            longitude: currentMapCoordinate.longitude
        )
        placemarks.append(placemark)
        alertMessage = "Saved \(placemark.name) at the current map center."
    }

    private func zoomToPlacemark(_ placemark: GISPlacemark) {
        let coordinate = CLLocationCoordinate2D(
            latitude: placemark.latitude,
            longitude: placemark.longitude
        )
        currentMapCoordinate = coordinate
        cameraPosition = .region(MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        ))
    }

    private func deletePlacemark(_ placemark: GISPlacemark) {
        placemarks.removeAll { $0.id == placemark.id }
    }

    private func zoomToLayer(_ layer: MapLayer) {
        let coordinates = layer.features.compactMap { $0.geometry }.flatMap { geometry in
            geometry.pointCoordinates
                + geometry.lineCoordinateGroups.flatMap { $0 }
                + geometry.polygonCoordinateGroups.flatMap { $0 }
        }
        guard !coordinates.isEmpty else {
            alertMessage = "This layer has no parsed geometries to zoom to."
            return
        }

        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        guard let minLatitude = latitudes.min(),
              let maxLatitude = latitudes.max(),
              let minLongitude = longitudes.min(),
              let maxLongitude = longitudes.max() else { return }

        let center = CLLocationCoordinate2D(
            latitude: (minLatitude + maxLatitude) / 2,
            longitude: (minLongitude + maxLongitude) / 2
        )
        let latitudeSpan = max((maxLatitude - minLatitude) * 1.35, 0.005)
        let longitudeSpan = max((maxLongitude - minLongitude) * 1.35, 0.005)
        currentMapCoordinate = center
        cameraPosition = .region(MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latitudeSpan, longitudeDelta: longitudeSpan)
        ))
    }

    private func toggleVisibility(for layer: MapLayer) {
        guard let index = layers.firstIndex(where: { $0.id == layer.id }) else { return }
        recordUndo()
        layers[index].isVisible.toggle()
    }

    private func removeLayer(_ layer: MapLayer) {
        recordUndo()
        layers.removeAll { $0.id == layer.id }
        if selectedLayerID == layer.id { selectedLayerID = nil }
    }

    private func deleteLayers(at offsets: IndexSet) {
        guard !offsets.isEmpty else { return }
        recordUndo()
        let ids = offsets.map { layers[$0].id }
        layers.removeAll { ids.contains($0.id) }
        if let selectedLayerID, ids.contains(selectedLayerID) {
            self.selectedLayerID = nil
        }
    }

    private func moveLayers(from source: IndexSet, to destination: Int) {
        recordUndo()
        layers.move(fromOffsets: source, toOffset: destination)
    }
}

#Preview {
    ContentView()
}
