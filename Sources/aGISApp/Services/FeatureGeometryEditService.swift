import Foundation

enum FeatureGeometryEditService {
    static func translated(
        _ feature: GeoJSONFeature,
        eastMeters: Double,
        northMeters: Double
    ) -> GeoJSONFeature {
        var result = feature
        if let geometry = feature.geometry {
            result.geometry = translated(
                geometry,
                eastMeters: eastMeters,
                northMeters: northMeters
            )
        }
        return result
    }

    private static func translated(
        _ geometry: GeoJSONGeometry,
        eastMeters: Double,
        northMeters: Double
    ) -> GeoJSONGeometry {
        var result = geometry
        if let coordinates = geometry.coordinates {
            result.coordinates = translateCoordinates(
                coordinates,
                eastMeters: eastMeters,
                northMeters: northMeters
            )
        }
        result.geometries = geometry.geometries?.map {
            translated($0, eastMeters: eastMeters, northMeters: northMeters)
        }
        return result
    }

    private static func translateCoordinates(
        _ value: JSONValue,
        eastMeters: Double,
        northMeters: Double
    ) -> JSONValue {
        guard let array = value.arrayValue else { return value }
        if array.count >= 2,
           let longitude = array[0].numberValue,
           let latitude = array[1].numberValue {
            let latitudeOffset = northMeters / 110_574.0
            let cosine = max(0.05, cos(latitude * .pi / 180))
            let longitudeOffset = eastMeters / (111_320.0 * cosine)
            var updated = [
                JSONValue.number(longitude + longitudeOffset),
                JSONValue.number(max(-90, min(90, latitude + latitudeOffset)))
            ]
            updated.append(contentsOf: array.dropFirst(2))
            return .array(updated)
        }
        return .array(array.map {
            translateCoordinates($0, eastMeters: eastMeters, northMeters: northMeters)
        })
    }
}
