import Foundation
import GISTools

enum PolygonOverlayOperation: String, CaseIterable, Identifiable {
    case intersection = "Intersection"
    case difference = "Difference"
    case union = "Union"
    var id: String { rawValue }
}

enum GISProcessingError: LocalizedError {
    case invalidDistance
    case invalidInput
    case noBufferResult
    case serializationFailed

    var errorDescription: String? {
        switch self {
        case .invalidDistance:
            return "Buffer distance must be a finite positive number of metres."
        case .invalidInput:
            return "The selected layer could not be converted into a valid GeoJSON feature collection."
        case .noBufferResult:
            return "No buffer geometry could be created from the selected features."
        case .serializationFailed:
            return "The processing output could not be serialized as GeoJSON."
        }
    }
}

/// Vector geoprocessing built on the pure-Swift GISTools geometry engine.
enum GISProcessingService {
    /// Creates a metric buffer after projecting input GeoJSON into Web Mercator.
    /// Results are reprojected back to EPSG:4326 for the aGIS map renderer.
    static func buffer(
        features: [GeoJSONFeature],
        distanceMeters: Double,
        dissolve: Bool
    ) throws -> [GeoJSONFeature] {
        guard distanceMeters.isFinite, distanceMeters > 0 else {
            throw GISProcessingError.invalidDistance
        }
        guard !features.isEmpty else {
            throw GISProcessingError.invalidInput
        }

        let sourceData = try GeoJSONService.encode(features)
        guard let source = GISTools.FeatureCollection(jsonData: sourceData) else {
            throw GISProcessingError.invalidInput
        }

        let metricSource = source.projected(to: .epsg3857)
        let bufferedCollection: GISTools.FeatureCollection

        if dissolve {
            guard let geometry = metricSource.buffered(
                by: distanceMeters,
                unionType: .overlapping
            ) else {
                throw GISProcessingError.noBufferResult
            }
            bufferedCollection = GISTools.FeatureCollection(GISTools.Feature(geometry), calculateBoundingBox: true)
        } else {
            let outputFeatures = metricSource.features.compactMap { feature -> GISTools.Feature? in
                guard let geometry = feature.geometry,
                      let bufferedGeometry = geometry.buffered(
                        by: distanceMeters,
                        unionType: .overlapping
                      ) else {
                    return nil
                }
                return GISTools.Feature(
                    bufferedGeometry,
                    id: feature.id,
                    properties: feature.properties
                )
            }
            guard !outputFeatures.isEmpty else {
                throw GISProcessingError.noBufferResult
            }
            bufferedCollection = GISTools.FeatureCollection(outputFeatures, calculateBoundingBox: true)
        }

        let geographicOutput = bufferedCollection.projected(to: .epsg4326)
        guard let resultData = geographicOutput.asJsonData() else {
            throw GISProcessingError.serializationFailed
        }
        return try GeoJSONService.decode(resultData).features
    }

    static func merge(
        first: [GeoJSONFeature],
        second: [GeoJSONFeature]
    ) throws -> [GeoJSONFeature] {
        guard !first.isEmpty || !second.isEmpty else { throw GISProcessingError.invalidInput }
        return first + second
    }

    /// Clips vector features to the bounding rectangle of an overlay layer.
    static func clip(
        features: [GeoJSONFeature],
        byMask mask: [GeoJSONFeature]
    ) throws -> [GeoJSONFeature] {
        let source = try featureCollection(features)
        let overlay = try featureCollection(mask)
        guard let bounds = overlay.calculateBoundingBox() else {
            throw GISProcessingError.invalidInput
        }
        guard let clipped = source.clipped(to: bounds) else { return [] }
        return try decode(clipped)
    }

    /// Dissolves polygon and multipolygon features by a selected attribute.
    static func dissolve(
        features: [GeoJSONFeature],
        by field: String
    ) throws -> [GeoJSONFeature] {
        guard !field.isEmpty else { throw GISProcessingError.invalidInput }
        let source = try featureCollection(features)
        let result = source.dissolved(by: field)
        return try decode(result)
    }

    static func convexHull(features: [GeoJSONFeature]) throws -> [GeoJSONFeature] {
        let source = try featureCollection(features)
        guard let hull = source.convexHull() else { throw GISProcessingError.noBufferResult }
        let collection = GISTools.FeatureCollection(GISTools.Feature(hull), calculateBoundingBox: true)
        return try decode(collection)
    }

    /// Polygon overlay uses the GISTools projection-aware boolean geometry operations.
    static func polygonOverlay(
        sourceFeatures: [GeoJSONFeature],
        maskFeatures: [GeoJSONFeature],
        operation: PolygonOverlayOperation
    ) throws -> [GeoJSONFeature] {
        let source = try featureCollection(sourceFeatures).projected(to: .epsg3857)
        let mask = try featureCollection(maskFeatures).projected(to: .epsg3857)
        guard let unionMask = mask.union(),
              let maskGeometry = unionMask.features.first?.geometry as? GISTools.PolygonGeometry else {
            throw GISProcessingError.invalidInput
        }

        let result = source.features.compactMap { feature -> GISTools.Feature? in
            guard let inputGeometry = feature.geometry else { return nil }
            let geometry: GISTools.MultiPolygon
            if let multiPolygon = inputGeometry as? GISTools.MultiPolygon {
                geometry = multiPolygon
            } else if let polygon = inputGeometry as? GISTools.Polygon {
                guard let singlePolygon = GISTools.MultiPolygon([polygon]) else { return nil }
                geometry = singlePolygon
            } else {
                return nil
            }
            let output: GISTools.PolygonGeometry?
            switch operation {
            case .intersection:
                output = geometry.intersection(with: maskGeometry)
            case .difference:
                output = geometry.difference(with: maskGeometry)
            case .union:
                output = geometry.union(with: maskGeometry)
            }
            guard let output else { return nil }
            return GISTools.Feature(output, id: feature.id, properties: feature.properties)
        }
        guard !result.isEmpty else { return [] }
        let collection = GISTools.FeatureCollection(result, calculateBoundingBox: true)
            .projected(to: .epsg4326)
        return try decode(collection)
    }

    private static func featureCollection(_ features: [GeoJSONFeature]) throws -> GISTools.FeatureCollection {
        guard !features.isEmpty else { throw GISProcessingError.invalidInput }
        let data = try GeoJSONService.encode(features)
        guard let collection = GISTools.FeatureCollection(jsonData: data) else {
            throw GISProcessingError.invalidInput
        }
        return collection
    }

    private static func decode(_ collection: GISTools.FeatureCollection) throws -> [GeoJSONFeature] {
        guard let data = collection.asJsonData() else { throw GISProcessingError.serializationFailed }
        return try GeoJSONService.decode(data).features
    }

}
