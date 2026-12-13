import Foundation
import SwiftUI
import GDALKit

struct MapLayer: Identifiable, Hashable {
    let id: UUID
    var name: String
    var kind: LayerKind
    var isVisible: Bool
    var color: Color
    var sourceURL: URL?
    var features: [GeoJSONFeature]
    var crs: String
    var raster: GDALRaster?
    var rasterCacheURL: URL?
    var rasterOpacity: Double

    init(
        id: UUID = UUID(),
        name: String,
        kind: LayerKind,
        isVisible: Bool = true,
        color: Color,
        sourceURL: URL? = nil,
        features: [GeoJSONFeature] = [],
        crs: String = "EPSG:4326",
        raster: GDALRaster? = nil,
        rasterCacheURL: URL? = nil,
        rasterOpacity: Double = 0.78
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isVisible = isVisible
        self.color = color
        self.sourceURL = sourceURL
        self.features = features
        self.crs = crs
        self.raster = raster
        self.rasterCacheURL = rasterCacheURL
        self.rasterOpacity = min(1, max(0, rasterOpacity))
    }

    static func == (lhs: MapLayer, rhs: MapLayer) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

enum LayerKind: String, CaseIterable {
    case raster = "Raster"
    case vector = "Vector"
    case basemap = "Basemap"
    case unknown = "Unknown"

    var symbol: String {
        switch self {
        case .raster: return "square.3.layers.3d"
        case .vector: return "point.3.connected.trianglepath.dotted"
        case .basemap: return "map"
        case .unknown: return "doc"
        }
    }

    static func from(fileExtension: String) -> LayerKind {
        switch fileExtension.lowercased() {
        case "tif", "tiff", "img", "vrt": return .raster
        case "mbtiles": return .basemap
        case "shp", "gpkg", "geojson", "json", "kml", "kmz", "gpx", "zip": return .vector
        default: return .unknown
        }
    }
}
