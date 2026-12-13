import Foundation
import MapKit
import SwiftUI

@_silgen_name("sqlite3_open_v2")
private func agis_sqlite3_open_v2(
    _ filename: UnsafePointer<CChar>,
    _ database: UnsafeMutablePointer<OpaquePointer?>,
    _ flags: Int32,
    _ vfs: UnsafePointer<CChar>?
) -> Int32

@_silgen_name("sqlite3_close")
private func agis_sqlite3_close(_ database: OpaquePointer?) -> Int32

@_silgen_name("sqlite3_prepare_v2")
private func agis_sqlite3_prepare_v2(
    _ database: OpaquePointer?,
    _ sql: UnsafePointer<CChar>,
    _ byteCount: Int32,
    _ statement: UnsafeMutablePointer<OpaquePointer?>,
    _ tail: UnsafeMutablePointer<UnsafePointer<CChar>?>?
) -> Int32

@_silgen_name("sqlite3_finalize")
private func agis_sqlite3_finalize(_ statement: OpaquePointer?) -> Int32

@_silgen_name("sqlite3_step")
private func agis_sqlite3_step(_ statement: OpaquePointer?) -> Int32

@_silgen_name("sqlite3_column_text")
private func agis_sqlite3_column_text(_ statement: OpaquePointer?, _ column: Int32) -> UnsafePointer<UInt8>?

@_silgen_name("sqlite3_column_bytes")
private func agis_sqlite3_column_bytes(_ statement: OpaquePointer?, _ column: Int32) -> Int32

@_silgen_name("sqlite3_column_int64")
private func agis_sqlite3_column_int64(_ statement: OpaquePointer?, _ column: Int32) -> Int64

@_silgen_name("sqlite3_column_blob")
private func agis_sqlite3_column_blob(_ statement: OpaquePointer?, _ column: Int32) -> UnsafeRawPointer?

@_silgen_name("sqlite3_bind_int")
private func agis_sqlite3_bind_int(_ statement: OpaquePointer?, _ index: Int32, _ value: Int32) -> Int32

private enum MBTilesSQLite {
    static let ok: Int32 = 0
    static let row: Int32 = 100
    static let openReadOnly: Int32 = 0x00000001
    static let openFullMutex: Int32 = 0x00010000
}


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
        defer { agis_sqlite3_close(database) }

        var metadata: [String: String] = [:]
        var statement: OpaquePointer?
        guard "SELECT name, value FROM metadata".withCString { agis_sqlite3_prepare_v2(database, $0, -1, &statement, nil) } == MBTilesSQLite.ok,
              let statement else {
            throw MBTilesError.invalidSchema
        }
        defer { agis_sqlite3_finalize(statement) }

        while agis_sqlite3_step(statement) == MBTilesSQLite.row {
            guard let keyPointer = agis_sqlite3_column_text(statement, 0),
                  let valuePointer = agis_sqlite3_column_text(statement, 1) else { continue }
            let key = String(decoding: UnsafeBufferPointer(
                start: keyPointer,
                count: Int(agis_agis_sqlite3_column_bytes(statement, 0))
            ), as: UTF8.self)
            let value = String(decoding: UnsafeBufferPointer(
                start: valuePointer,
                count: Int(agis_sqlite3_column_bytes(statement, 1))
            ), as: UTF8.self)
            metadata[key] = value
        }

        var countStatement: OpaquePointer?
        guard "SELECT COUNT(*) FROM tiles".withCString { agis_sqlite3_prepare_v2(database, $0, -1, &countStatement, nil) } == MBTilesSQLite.ok,
              let countStatement else {
            throw MBTilesError.invalidSchema
        }
        defer { agis_sqlite3_finalize(countStatement) }
        guard agis_sqlite3_step(countStatement) == MBTilesSQLite.row else { throw MBTilesError.invalidSchema }
        let count = Int(agis_sqlite3_column_int64(countStatement, 0))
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
        defer { agis_sqlite3_close(database) }

        let sql = "SELECT tile_data FROM tiles WHERE zoom_level = ? AND tile_column = ? AND tile_row = ? LIMIT 1"
        var statement: OpaquePointer?
        guard sql.withCString({ agis_sqlite3_prepare_v2(database, $0, -1, &statement, nil) }) == MBTilesSQLite.ok,
              let statement else { return nil }
        defer { agis_sqlite3_finalize(statement) }

        agis_sqlite3_bind_int(statement, 1, Int32(zoom))
        agis_sqlite3_bind_int(statement, 2, Int32(column))
        agis_sqlite3_bind_int(statement, 3, Int32(row))

        guard agis_sqlite3_step(statement) == MBTilesSQLite.row,
              let blob = agis_sqlite3_column_blob(statement, 0) else { return nil }
        let length = Int(agis_sqlite3_column_bytes(statement, 0))
        guard length > 0 else { return nil }
        return Data(bytes: blob, count: length)
    }

    private static func openDatabase(_ url: URL) throws -> OpaquePointer {
        var database: OpaquePointer?
        let flags = MBTilesSQLite.openReadOnly | MBTilesSQLite.openFullMutex
        guard url.path.withCString { agis_sqlite3_open_v2($0, &database, flags, nil) } == MBTilesSQLite.ok,
              let database else {
            if let database { agis_sqlite3_close(database) }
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
