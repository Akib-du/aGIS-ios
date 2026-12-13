import Foundation
import CoreLocation

/// JSON value that preserves arbitrary GeoJSON feature properties.
enum JSONValue: Codable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([String: JSONValue].self) { self = .object(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    var arrayValue: [JSONValue]? { if case .array(let value) = self { return value }; return nil }
    var numberValue: Double? { if case .number(let value) = self { return value }; return nil }
    var stringValue: String? { if case .string(let value) = self { return value }; return nil }
}

struct GeoJSONGeometry: Codable, Hashable {
    var type: String
    var coordinates: JSONValue?
    var geometries: [GeoJSONGeometry]?

    var pointCoordinates: [CLLocationCoordinate2D] {
        guard let coordinates else { return [] }
        switch type {
        case "Point":
            return Self.position(coordinates).map { [$0] } ?? []
        case "MultiPoint":
            return Self.positions(coordinates)
        default:
            return []
        }
    }

    var lineCoordinateGroups: [[CLLocationCoordinate2D]] {
        guard let coordinates else { return [] }
        switch type {
        case "LineString":
            let line = Self.positions(coordinates)
            return line.isEmpty ? [] : [line]
        case "MultiLineString":
            return coordinates.arrayValue?.compactMap { value in
                let line = Self.positions(value)
                return line.isEmpty ? nil : line
            } ?? []
        default:
            return []
        }
    }

    var polygonCoordinateGroups: [[CLLocationCoordinate2D]] {
        guard let coordinates else { return [] }
        switch type {
        case "Polygon":
            guard let rings = coordinates.arrayValue, let exterior = rings.first else { return [] }
            let ring = Self.positions(exterior)
            return ring.count >= 3 ? [ring] : []
        case "MultiPolygon":
            return coordinates.arrayValue?.compactMap { polygon in
                guard let exterior = polygon.arrayValue?.first else { return nil }
                let ring = Self.positions(exterior)
                return ring.count >= 3 ? ring : nil
            } ?? []
        case "GeometryCollection":
            return geometries?.flatMap { $0.polygonCoordinateGroups } ?? []
        default:
            return []
        }
    }

    private static func positions(_ value: JSONValue) -> [CLLocationCoordinate2D] {
        value.arrayValue?.compactMap(position) ?? []
    }

    private static func position(_ value: JSONValue) -> CLLocationCoordinate2D? {
        guard let numbers = value.arrayValue, numbers.count >= 2,
              let longitude = numbers[0].numberValue,
              let latitude = numbers[1].numberValue,
              longitude.isFinite, latitude.isFinite,
              (-180.0...180.0).contains(longitude),
              (-90.0...90.0).contains(latitude) else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct GeoJSONFeature: Codable, Identifiable, Hashable {
    var id: String
    var type: String
    var geometry: GeoJSONGeometry?
    var properties: [String: JSONValue]?

    init(id: String = UUID().uuidString, type: String = "Feature",
         geometry: GeoJSONGeometry?, properties: [String: JSONValue]? = nil) {
        self.id = id
        self.type = type
        self.geometry = geometry
        self.properties = properties
    }

    var displayName: String {
        properties?["name"]?.stringValue
            ?? properties?["Name"]?.stringValue
            ?? properties?["id"]?.stringValue
            ?? "Feature"
    }
}

struct GeoJSONFeatureCollection: Codable {
    var type: String = "FeatureCollection"
    var features: [GeoJSONFeature]
}

enum GeoJSONError: LocalizedError {
    case unsupportedDocument
    case invalidFeatureCollection
    case emptyGeometry

    var errorDescription: String? {
        switch self {
        case .unsupportedDocument: return "The selected JSON file is not a GeoJSON Feature or FeatureCollection."
        case .invalidFeatureCollection: return "The GeoJSON FeatureCollection is invalid."
        case .emptyGeometry: return "The GeoJSON file contains no supported geometries."
        }
    }
}

enum GeoJSONService {
    static func decode(_ data: Data) throws -> GeoJSONFeatureCollection {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dictionary = object as? [String: Any],
              let type = dictionary["type"] as? String else {
            throw GeoJSONError.unsupportedDocument
        }

        let decoder = JSONDecoder()
        if type == "FeatureCollection" {
            let collection = try decoder.decode(GeoJSONFeatureCollection.self, from: data)
            guard collection.type == "FeatureCollection" else { throw GeoJSONError.invalidFeatureCollection }
            return collection
        }
        if type == "Feature" {
            let feature = try decoder.decode(GeoJSONFeature.self, from: data)
            return GeoJSONFeatureCollection(features: [feature])
        }
        throw GeoJSONError.unsupportedDocument
    }

    static func encode(_ features: [GeoJSONFeature]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(GeoJSONFeatureCollection(features: features))
    }
}
