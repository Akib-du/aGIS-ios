import Foundation
import SQLite3
import MapKit

struct MBTilesMetadata: Sendable {
    var name: String
    var format: String
    var scheme: String
    var minZoom: Int
    var maxZoom: Int
    var bounds: [Double]
    var attribution: String
    var tileCount: Int
}

enum MBTilesError: LocalizedError {
    case cannotOpen
    case invalidSchema
    case noTiles
    case invalidMetadata

    var errorDescription: String? {
        switch self {
        case .cannotOpen: return "The MBTiles database could not be opened."
        case .invalidSchema: return "The MBTiles file does not contain the standard metadata and tiles tables."
        case .noTiles: return "The MBTiles package contains no map tiles."
        case .invalidMetadata: return "The MBTiles metadata is invalid or has unsupported bounds."
        }
    }
}

enum MBTilesService {
    static func inspect(_ url: URL) throws -> MBTilesMetadata {
        let database = try openDatabase(url)
        defer { sqlite3_close(database) }

        var metadata: [String: String] = [:]
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT name, value FROM metadata", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw MBTilesError.invalidSchema
        }
        defer { sqlite3_finalize(statement) }

        while sqlite3_step(statement) == SQLITE_ROW {
            guard let keyPointer = sqlite3_column_text(statement, 0),
                  let valuePointer = sqlite3_column_text(statement, 1) else { continue }
            let key = String(cString: keyPointer)
            let value = String(cString: valuePointer)
            metadata[key] = value
        }

        var countStatement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT COUNT(*) FROM tiles", -1, &countStatement, nil) == SQLITE_OK,
              let countStatement else {
            throw MBTilesError.invalidSchema
        }
        defer { sqlite3_finalize(countStatement) }
        guard sqlite3_step(countStatement) == SQLITE_ROW else { throw MBTilesError.invalidSchema }
        let count = Int(sqlite3_column_int64(countStatement, 0))
        guard count > 0 else { throw MBTilesError.noTiles }

        let zoomMin = Int(metadata["minzoom"] ?? "") ?? 0
        let zoomMax = Int(metadata["maxzoom"] ?? "") ?? 18
        let bounds = (metadata["bounds"] ?? "-180,-85.05112878,180,85.05112878")
            .split(separator: ",")
            .compactMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        guard bounds.count == 4, bounds.allSatisfy({ $0.isFinite }),
              bounds[0] < bounds[2], bounds[1] < bounds[3] else {
            throw MBTilesError.invalidMetadata
        }

        return MBTilesMetadata(
            name: metadata["name"] ?? url.deletingPathExtension().lastPathComponent,
            format: metadata["format"] ?? "png",
            scheme: (metadata["scheme"] ?? "tms").lowercased(),
            minZoom: max(0, zoomMin),
            maxZoom: max(zoomMin, zoomMax),
            bounds: bounds,
            attribution: metadata["attribution"] ?? "",
            tileCount: count
        )
    }

    static func tileData(
        databaseURL: URL,
        zoom: Int,
        column: Int,
        row: Int
    ) -> Data? {
        guard let database = try? openDatabase(databaseURL) else { return nil }
        defer { sqlite3_close(database) }

        let sql = "SELECT tile_data FROM tiles WHERE zoom_level = ? AND tile_column = ? AND tile_row = ? LIMIT 1"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { return nil }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_int(statement, 1, Int32(zoom))
        sqlite3_bind_int(statement, 2, Int32(column))
        sqlite3_bind_int(statement, 3, Int32(row))

        guard sqlite3_step(statement) == SQLITE_ROW,
              let blob = sqlite3_column_blob(statement, 0) else { return nil }
        let length = Int(sqlite3_column_bytes(statement, 0))
        guard length > 0 else { return nil }
        return Data(bytes: blob, count: length)
    }

    private static func openDatabase(_ url: URL) throws -> OpaquePointer {
        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(url.path, &database, flags, nil) == SQLITE_OK,
              let database else {
            if let database { sqlite3_close(database) }
            throw MBTilesError.cannotOpen
        }
        return database
    }
}

final class OfflineMBTilesOverlay: MKTileOverlay {
    private let databaseURL: URL
    private let scheme: String

    init(url: URL, metadata: MBTilesMetadata) {
        databaseURL = url
        scheme = metadata.scheme
        super.init(urlTemplate: nil)
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = metadata.minZoom
        maximumZ = metadata.maxZoom
        canReplaceMapContent = true
    }

    override func loadTile(
        at path: MKTileOverlayPath,
        result: @escaping (Data?, Error?) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let tileCount = 1 << path.z
            let row = self.scheme == "xyz" ? path.y : tileCount - 1 - path.y
            let data = MBTilesService.tileData(
                databaseURL: self.databaseURL,
                zoom: path.z,
                column: path.x,
                row: row
            )
            result(data, nil)
        }
    }
}

struct OfflineMBTilesMapView: View {
    let layerName: String
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @State private var metadata: MBTilesMetadata?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if let metadata {
                    VStack(spacing: 0) {
                        OfflineMBTilesMapSurface(url: url, metadata: metadata)
                            .ignoresSafeArea(edges: .bottom)
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(metadata.name)
                                    .font(.subheadline.weight(.semibold))
                                Text("\(metadata.tileCount.formatted()) tiles • zoom \(metadata.minZoom)–\(metadata.maxZoom) • \(metadata.format.uppercased())")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if !metadata.attribution.isEmpty {
                                    Text(metadata.attribution)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "wifi.slash")
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(.bar)
                    }
                } else if let errorMessage {
                    ContentUnavailableView(
                        "Offline map unavailable",
                        systemImage: "map",
                        description: Text(errorMessage)
                    )
                } else {
                    ProgressView("Opening offline map…")
                }
            }
            .navigationTitle(layerName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                do {
                    metadata = try await Task.detached(priority: .userInitiated) {
                        try MBTilesService.inspect(url)
                    }.value
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

private struct OfflineMBTilesMapSurface: UIViewRepresentable {
    let url: URL
    let metadata: MBTilesMetadata

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.mapType = .standard

        let overlay = OfflineMBTilesOverlay(url: url, metadata: metadata)
        context.coordinator.overlay = overlay
        map.addOverlay(overlay, level: .aboveLabels)

        let bounds = metadata.bounds
        let center = CLLocationCoordinate2D(
            latitude: (bounds[1] + bounds[3]) / 2,
            longitude: (bounds[0] + bounds[2]) / 2
        )
        let region = MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(
                latitudeDelta: max(0.01, bounds[3] - bounds[1]),
                longitudeDelta: max(0.01, bounds[2] - bounds[0])
            )
        )
        map.setRegion(region, animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {}

    final class Coordinator: NSObject, MKMapViewDelegate {
        var overlay: OfflineMBTilesOverlay?

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tileOverlay = overlay as? OfflineMBTilesOverlay {
                return MKTileOverlayRenderer(tileOverlay: tileOverlay)
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}
