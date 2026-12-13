import Foundation
import GISTools
import GISToolsShapefile
import GISToolsGeoPackage
import CGDAL
import ZIPFoundation

enum GISVectorIOError: LocalizedError {
    case serializationFailed
    case emptyLayer
    case invalidOutputName
    case noFeatureTables
    case datasetOpenFailed
    case noVectorLayers
    case layerNotFound(String)
    case missingLayerCRS(String)
    case coordinateTransformFailed(String)

    var errorDescription: String? {
        switch self {
        case .serializationFailed:
            return "The GIS library could not serialize the selected vector dataset."
        case .emptyLayer:
            return "There are no vector features to export."
        case .invalidOutputName:
            return "The selected layer name could not be converted into a valid output filename."
        case .noFeatureTables:
            return "This GeoPackage has no vector feature tables. Raster tile tables are not yet rendered."
        case .datasetOpenFailed:
            return "GDAL could not open the selected File Geodatabase. Check that the .gdb directory is complete and supported."
        case .noVectorLayers:
            return "No vector feature classes were found in the selected dataset."
        case .layerNotFound(let name):
            return "The vector layer '\(name)' was not found in this dataset."
        case .missingLayerCRS(let name):
            return "The File Geodatabase layer '\(name)' does not define a coordinate reference system; import was stopped to avoid placing features at the wrong location."
        case .coordinateTransformFailed(let name):
            return "The File Geodatabase layer '\(name)' could not be transformed to EPSG:4326."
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


    static func fileGDBLayers(in url: URL) throws -> [String] {
        let flags = UInt32(GDAL_OF_VECTOR | GDAL_OF_READONLY)
        guard let dataset = url.path.withCString({ GDALOpenEx($0, flags, nil, nil, nil) }) else {
            throw GISVectorIOError.datasetOpenFailed
        }
        defer { GDALClose(dataset) }
        let count = Int(GDALDatasetGetLayerCount(dataset))
        let names = (0..<count).compactMap { index -> String? in
            guard let layer = GDALDatasetGetLayer(dataset, Int32(index)),
                  let name = OGR_L_GetName(layer) else { return nil }
            return String(cString: name)
        }
        guard !names.isEmpty else { throw GISVectorIOError.noVectorLayers }
        return names
    }

    static func readFileGDBLayer(from url: URL, layerName: String) throws -> [GeoJSONFeature] {
        let flags = UInt32(GDAL_OF_VECTOR | GDAL_OF_READONLY)
        guard let dataset = url.path.withCString({ GDALOpenEx($0, flags, nil, nil, nil) }) else {
            throw GISVectorIOError.datasetOpenFailed
        }
        defer { GDALClose(dataset) }
        guard let layer = layerName.withCString({ GDALDatasetGetLayerByName(dataset, $0) }) else {
            throw GISVectorIOError.layerNotFound(layerName)
        }
        guard let layerSRS = OGR_L_GetSpatialRef(layer),
              let sourceSRS = OSRClone(layerSRS),
              let targetSRS = OSRNewSpatialReference(nil) else {
            throw GISVectorIOError.missingLayerCRS(layerName)
        }
        defer {
            OSRDestroySpatialReference(sourceSRS)
            OSRDestroySpatialReference(targetSRS)
        }
        guard OSRImportFromEPSG(targetSRS, 4326) == OGRERR_NONE else {
            throw GISVectorIOError.coordinateTransformFailed(layerName)
        }
        OSRSetAxisMappingStrategy(sourceSRS, OAMS_TRADITIONAL_GIS_ORDER)
        OSRSetAxisMappingStrategy(targetSRS, OAMS_TRADITIONAL_GIS_ORDER)
        guard let coordinateTransform = OCTNewCoordinateTransformation(sourceSRS, targetSRS) else {
            throw GISVectorIOError.coordinateTransformFailed(layerName)
        }
        defer { OCTDestroyCoordinateTransformation(coordinateTransform) }

        OGR_L_ResetReading(layer)
        var output: [GeoJSONFeature] = []
        while let feature = OGR_L_GetNextFeature(layer) {
            defer { OGR_F_Destroy(feature) }
            guard let geometry = OGR_F_GetGeometryRef(feature) else { continue }
            guard OGR_G_Transform(geometry, coordinateTransform) == OGRERR_NONE else {
                throw GISVectorIOError.coordinateTransformFailed(layerName)
            }
            guard let rawJSON = OGR_G_ExportToJson(geometry) else { continue }
            let geometryJSON = String(cString: rawJSON)
            VSIFree(UnsafeMutableRawPointer(rawJSON))

            guard let geometryData = geometryJSON.data(using: .utf8),
                  let geometryObject = try? JSONSerialization.jsonObject(with: geometryData) else {
                continue
            }

            var properties: [String: String] = [:]
            let fieldCount = Int(OGR_F_GetFieldCount(feature))
            if fieldCount > 0 {
                for fieldIndex in 0..<fieldCount {
                    let index = Int32(fieldIndex)
                    guard OGR_F_IsFieldSetAndNotNull(feature, index) != 0,
                          let definition = OGR_F_GetFieldDefnRef(feature, index),
                          let rawName = OGR_Fld_GetNameRef(definition),
                          let rawValue = OGR_F_GetFieldAsString(feature, index) else {
                        continue
                    }
                    properties[String(cString: rawName)] = String(cString: rawValue)
                }
            }

            let featureJSON: [String: Any] = [
                "type": "Feature",
                "geometry": geometryObject,
                "properties": properties
            ]
            guard let data = try? JSONSerialization.data(withJSONObject: featureJSON),
                  let parsed = try? GeoJSONService.decode(data) else { continue }
            output.append(contentsOf: parsed.features)
        }
        guard !output.isEmpty else { throw GISVectorIOError.noVectorLayers }
        return output
    }


    static func shapefileArchive(features: [GeoJSONFeature], layerName: String) throws -> Data {
        guard !features.isEmpty else { throw GISVectorIOError.emptyLayer }
        let safeName = safeDatasetName(layerName)
        guard !safeName.isEmpty else { throw GISVectorIOError.invalidOutputName }

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("aGIS_SHP_\(UUID().uuidString)", isDirectory: true)
        let outputFolder = folder.appendingPathComponent(safeName, isDirectory: true)
        let archiveURL = folder.appendingPathComponent("\(safeName).zip")
        defer { try? FileManager.default.removeItem(at: folder) }

        try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)
        let collection = try makeWGS84Collection(features)
        let baseURL = outputFolder.appendingPathComponent(safeName, isDirectory: false)
        try ShapefileCoder.write(collection, to: baseURL)

        let archive = try Archive(url: archiveURL, accessMode: .create)
        let components = ["shp", "shx", "dbf", "prj", "cpg"]
        for ext in components {
            let fileURL = baseURL.appendingPathExtension(ext)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            try archive.addEntry(with: "\(safeName).\(ext)", fileURL: fileURL)
        }
        return try Data(contentsOf: archiveURL)
    }

    static func geoPackageData(
        features: [GeoJSONFeature],
        layerName: String
    ) throws -> Data {
        guard !features.isEmpty else { throw GISVectorIOError.emptyLayer }
        let safeName = safeDatasetName(layerName)
        guard !safeName.isEmpty else { throw GISVectorIOError.invalidOutputName }

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("aGIS_GPKG_\(UUID().uuidString)", isDirectory: true)
        let outputURL = folder.appendingPathComponent("\(safeName).gpkg")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let collection = try makeWGS84Collection(features)
        try GeoPackageCoder.write(
            collection,
            to: outputURL,
            table: safeName,
            createSpatialIndex: true
        )
        return try Data(contentsOf: outputURL)
    }

    private static func makeWGS84Collection(_ features: [GeoJSONFeature]) throws -> GISTools.FeatureCollection {
        let data = try GeoJSONService.encode(features)
        guard let collection = GISTools.FeatureCollection(jsonData: data) else {
            throw GISVectorIOError.serializationFailed
        }
        return collection.projected(to: .epsg4326)
    }

    private static func safeDatasetName(_ name: String) -> String {
        let scalars = name.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "-"
                ? Character(scalar)
                : "_"
        }
        let cleaned = String(scalars)
            .trimmingCharacters(in: CharacterSet(charactersIn: "._-"))
        return cleaned.isEmpty ? "aGIS_Layer" : String(cleaned.prefix(48))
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
