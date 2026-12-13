import Foundation
import GISTools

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
}
