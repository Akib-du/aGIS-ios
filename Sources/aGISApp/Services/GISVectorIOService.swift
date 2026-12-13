import Foundation
import GISTools
import GISToolsShapefile
import GISToolsGeoPackage

enum GISVectorIOError: LocalizedError {
    case serializationFailed
    case noFeatureTables

    var errorDescription: String? {
        switch self {
        case .serializationFailed:
            return "The GIS library could not serialize the selected vector dataset."
        case .noFeatureTables:
            return "This GeoPackage has no vector feature tables. Raster tile tables are not yet rendered."
        }
    }
}

/// Bridges native GISTools datasets into aGIS's map-layer model.
enum GISVectorIOService {
    static func readShapefile(from url: URL) throws -> [GeoJSONFeature] {
        let collection = try ShapefileCoder.read(
            from: url,
            calculateBoundingBox: true
        )
        return try decodeWGS84(collection)
    }

    static func geopackageFeatureTables(in url: URL) async throws -> [String] {
        let connection = try GeoPackageConnection(url: url, readOnly: true)
        do {
            let tables = try await connection.featureTables()
            await connection.close()
            let names = tables.map(\.tableName)
            guard !names.isEmpty else { throw GISVectorIOError.noFeatureTables }
            return names
        } catch {
            await connection.close()
            throw error
        }
    }

    static func readGeoPackage(
        from url: URL,
        table: String
    ) throws -> [GeoJSONFeature] {
        let collection = try GeoPackageCoder.read(from: url, table: table)
        return try decodeWGS84(collection)
    }

    private static func decodeWGS84(
        _ collection: GISTools.FeatureCollection
    ) throws -> [GeoJSONFeature] {
        let wgs84 = collection.projected(to: .epsg4326)
        guard let data = wgs84.asJsonData() else {
            throw GISVectorIOError.serializationFailed
        }
        return try GeoJSONService.decode(data).features
    }
}
