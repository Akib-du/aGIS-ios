import Foundation

enum FeatureGeometryValidationError: LocalizedError {
    case missingGeometry
    case unsupportedGeometry(String)
    case invalidCoordinates
    case insufficientVertices(String)
    case unclosedPolygon

    var errorDescription: String? {
        switch self {
        case .missingGeometry:
            return "The selected feature has no geometry."
        case .unsupportedGeometry(let type):
            return "Geometry validation does not support \(type)."
        case .invalidCoordinates:
            return "The geometry contains a non-finite or out-of-range coordinate."
        case .insufficientVertices(let type):
            return "\(type) does not contain enough vertices."
        case .unclosedPolygon:
            return "A polygon ring must contain at least four positions and close at its first coordinate."
        }
    }
}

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

    static func vertexCount(in feature: GeoJSONFeature) -> Int {
        guard let geometry = feature.geometry else { return 0 }
        return coordinateCount(geometry.coordinates)
            + (geometry.geometries ?? []).reduce(0) { $0 + geometryVertexCount($1) }
    }

    static func movedVertex(
        in feature: GeoJSONFeature,
        oneBasedIndex: Int,
        eastMeters: Double,
        northMeters: Double
    ) -> GeoJSONFeature? {
        guard oneBasedIndex > 0,
              eastMeters.isFinite,
              northMeters.isFinite,
              var geometry = feature.geometry else { return nil }

        let count = vertexCount(in: feature)
        guard oneBasedIndex <= count else { return nil }

        var cursor = 0
        let movedGeometry = movingVertex(
            in: geometry,
            cursor: &cursor,
            target: oneBasedIndex,
            eastMeters: eastMeters,
            northMeters: northMeters
        )

        var result = feature
        result.geometry = movedGeometry
        return result
    }

    static func validate(_ feature: GeoJSONFeature) -> Result<Void, FeatureGeometryValidationError> {
        guard let geometry = feature.geometry else {
            return .failure(.missingGeometry)
        }
        guard coordinatesAreValid(geometry.coordinates),
              (geometry.geometries ?? []).allSatisfy({ coordinatesAreValid($0.coordinates) }) else {
            return .failure(.invalidCoordinates)
        }

        switch geometry.type {
        case "Point":
            guard coordinateCount(geometry.coordinates) == 1 else {
                return .failure(.insufficientVertices("Point"))
            }
        case "MultiPoint":
            guard coordinateCount(geometry.coordinates) >= 1 else {
                return .failure(.insufficientVertices("MultiPoint"))
            }
        case "LineString":
            guard positionCount(geometry.coordinates) >= 2 else {
                return .failure(.insufficientVertices("LineString"))
            }
        case "MultiLineString":
            let lines = geometry.coordinates?.arrayValue ?? []
            guard !lines.isEmpty, lines.allSatisfy({ positionCount($0) >= 2 }) else {
                return .failure(.insufficientVertices("MultiLineString"))
            }
        case "Polygon":
            guard let rings = geometry.coordinates?.arrayValue, !rings.isEmpty else {
                return .failure(.insufficientVertices("Polygon"))
            }
            guard rings.allSatisfy(ringIsClosedAndValid) else {
                return .failure(.unclosedPolygon)
            }
        case "MultiPolygon":
            let polygons = geometry.coordinates?.arrayValue ?? []
            guard !polygons.isEmpty else { return .failure(.insufficientVertices("MultiPolygon")) }
            for polygon in polygons {
                guard let rings = polygon.arrayValue, !rings.isEmpty else {
                    return .failure(.insufficientVertices("MultiPolygon"))
                }
                guard rings.allSatisfy(ringIsClosedAndValid) else {
                    return .failure(.unclosedPolygon)
                }
            }
        case "GeometryCollection":
            for child in geometry.geometries ?? [] {
                let childFeature = GeoJSONFeature(geometry: child)
                if case .failure(let error) = validate(childFeature) { return .failure(error) }
            }
        default:
            return .failure(.unsupportedGeometry(geometry.type))
        }
        return .success(())
    }

    private static func geometryVertexCount(_ geometry: GeoJSONGeometry) -> Int {
        coordinateCount(geometry.coordinates)
            + (geometry.geometries ?? []).reduce(0) { $0 + geometryVertexCount($1) }
    }

    private static func coordinateCount(_ value: JSONValue?) -> Int {
        guard let value else { return 0 }
        guard let array = value.arrayValue else { return 0 }
        if array.count >= 2,
           array[0].numberValue != nil,
           array[1].numberValue != nil {
            return 1
        }
        return array.reduce(0) { $0 + coordinateCount($1) }
    }

    private static func positionCount(_ value: JSONValue?) -> Int {
        coordinateCount(value)
    }

    private static func coordinatesAreValid(_ value: JSONValue?) -> Bool {
        guard let value else { return true }
        guard let array = value.arrayValue else { return false }
        if array.count >= 2,
           let longitude = array[0].numberValue,
           let latitude = array[1].numberValue {
            return longitude.isFinite && latitude.isFinite
                && (-180.0...180.0).contains(longitude)
                && (-90.0...90.0).contains(latitude)
        }
        return array.allSatisfy { coordinatesAreValid($0) }
    }

    private static func ringIsClosedAndValid(_ value: JSONValue) -> Bool {
        guard let positions = value.arrayValue,
              positions.count >= 4,
              positions.first == positions.last else { return false }
        return positions.allSatisfy { coordinateCount($0) == 1 }
    }

    private static func movingVertex(
        in geometry: GeoJSONGeometry,
        cursor: inout Int,
        target: Int,
        eastMeters: Double,
        northMeters: Double
    ) -> GeoJSONGeometry {
        var result = geometry
        result.coordinates = moveCoordinate(
            geometry.coordinates,
            cursor: &cursor,
            target: target,
            eastMeters: eastMeters,
            northMeters: northMeters
        )
        result.geometries = geometry.geometries?.map { child in
            movingVertex(
                in: child,
                cursor: &cursor,
                target: target,
                eastMeters: eastMeters,
                northMeters: northMeters
            )
        }
        return result
    }

    private static func moveCoordinate(
        _ value: JSONValue?,
        cursor: inout Int,
        target: Int,
        eastMeters: Double,
        northMeters: Double
    ) -> JSONValue? {
        guard let value, let array = value.arrayValue else { return value }
        if array.count >= 2,
           let longitude = array[0].numberValue,
           let latitude = array[1].numberValue {
            cursor += 1
            guard cursor == target else { return value }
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
            moveCoordinate(
                $0,
                cursor: &cursor,
                target: target,
                eastMeters: eastMeters,
                northMeters: northMeters
            ) ?? $0
        })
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
