import Foundation

enum KMLError: LocalizedError {
    case invalidDocument
    case noSupportedFeatures

    var errorDescription: String? {
        switch self {
        case .invalidDocument: return "The selected KML document could not be parsed."
        case .noSupportedFeatures: return "No supported Point, LineString or Polygon placemarks were found."
        }
    }
}

enum KMLService {
    static func decode(_ data: Data) throws -> [GeoJSONFeature] {
        let delegate = KMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), !delegate.features.isEmpty else {
            if parser.parserError != nil { throw KMLError.invalidDocument }
            throw KMLError.noSupportedFeatures
        }
        return delegate.features
    }

    static func encode(_ features: [GeoJSONFeature]) throws -> Data {
        let placemarks = features.compactMap { feature -> String? in
            guard let geometry = feature.geometry else { return nil }
            let nameValue = feature.properties?["name"]
                ?? feature.properties?["Name"]
                ?? .string(feature.id)
            let name = xmlEscape(nameValue.displayString)
            let geometryXML = encodeGeometry(geometry)
            guard !geometryXML.isEmpty else { return nil }
            return "<Placemark><name>\(name)</name>\(geometryXML)</Placemark>"
        }
        guard !placemarks.isEmpty else { throw KMLError.noSupportedFeatures }
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <kml xmlns="http://www.opengis.net/kml/2.2"><Document>
        \(placemarks.joined(separator: "\n"))
        </Document></kml>
        """
        guard let data = xml.data(using: .utf8) else { throw KMLError.invalidDocument }
        return data
    }

    private static func encodeGeometry(_ geometry: GeoJSONGeometry) -> String {
        switch geometry.type {
        case "Point":
            guard let coordinate = geometry.coordinates,
                  let text = coordinateText(coordinate) else { return "" }
            return "<Point><coordinates>\(text)</coordinates></Point>"
        case "MultiPoint":
            let points = geometry.coordinates?.arrayValue?.compactMap { coordinateText($0) } ?? []
            return multiGeometry(points.map { "<Point><coordinates>\($0)</coordinates></Point>" })
        case "LineString":
            let coordinates = geometry.coordinates?.arrayValue?.compactMap { coordinateText($0) } ?? []
            guard coordinates.count >= 2 else { return "" }
            return "<LineString><tessellate>1</tessellate><coordinates>\(coordinates.joined(separator: " "))</coordinates></LineString>"
        case "MultiLineString":
            let lines = geometry.coordinates?.arrayValue?.compactMap { line -> String? in
                let positions = line.arrayValue?.compactMap { coordinateText($0) } ?? []
                guard positions.count >= 2 else { return nil }
                return "<LineString><tessellate>1</tessellate><coordinates>\(positions.joined(separator: " "))</coordinates></LineString>"
            } ?? []
            return multiGeometry(lines)
        case "Polygon":
            return encodePolygon(geometry.coordinates)
        case "MultiPolygon":
            let polygons = geometry.coordinates?.arrayValue?.compactMap { encodePolygon($0) } ?? []
            return multiGeometry(polygons)
        case "GeometryCollection":
            return multiGeometry((geometry.geometries ?? []).map(encodeGeometry).filter { !$0.isEmpty })
        default:
            return ""
        }
    }

    private static func encodePolygon(_ coordinates: JSONValue?) -> String {
        guard let rings = coordinates?.arrayValue, let outer = rings.first else { return "" }
        let outerCoordinates = outer.arrayValue?.compactMap { coordinateText($0) } ?? []
        guard outerCoordinates.count >= 4 else { return "" }
        var ringXML = "<outerBoundaryIs><LinearRing><coordinates>\(outerCoordinates.joined(separator: " "))</coordinates></LinearRing></outerBoundaryIs>"
        for ring in rings.dropFirst() {
            let points = ring.arrayValue?.compactMap { coordinateText($0) } ?? []
            if points.count >= 4 {
                ringXML += "<innerBoundaryIs><LinearRing><coordinates>\(points.joined(separator: " "))</coordinates></LinearRing></innerBoundaryIs>"
            }
        }
        return "<Polygon><tessellate>1</tessellate>\(ringXML)</Polygon>"
    }

    private static func multiGeometry(_ children: [String]) -> String {
        guard !children.isEmpty else { return "" }
        return "<MultiGeometry>\(children.joined())</MultiGeometry>"
    }

    private static func coordinateText(_ value: JSONValue) -> String? {
        guard let pair = value.arrayValue, pair.count >= 2,
              let longitude = pair[0].numberValue,
              let latitude = pair[1].numberValue,
              longitude.isFinite, latitude.isFinite else { return nil }
        let altitude = pair.count > 2 ? (pair[2].numberValue ?? 0) : 0
        return String(
            format: "%.8f,%.8f,%.2f",
            locale: Locale(identifier: "en_US_POSIX"),
            longitude, latitude, altitude
        )
    }

    private static func xmlEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

private final class KMLParserDelegate: NSObject, XMLParserDelegate {
    private var insidePlacemark = false
    private var currentName = ""
    private var geometryStack: [String] = []
    private var activeElement: String?
    private var textBuffer = ""
    private var polygonRings: [[JSONValue]] = []
    private var currentRingIsInner = false
    private var ringIsActive = false

    private(set) var features: [GeoJSONFeature] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        let element = localName(elementName)
        switch element {
        case "placemark":
            insidePlacemark = true
            currentName = ""
            geometryStack = []
        case "point", "linestring", "polygon":
            if insidePlacemark {
                geometryStack.append(element)
                if element == "polygon" { polygonRings = [] }
            }
        case "outerboundaryis":
            if insidePlacemark { currentRingIsInner = false; ringIsActive = true }
        case "innerboundaryis":
            if insidePlacemark { currentRingIsInner = true; ringIsActive = true }
        case "name", "coordinates":
            if insidePlacemark {
                activeElement = element
                textBuffer = ""
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if activeElement != nil { textBuffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let element = localName(elementName)
        if element == activeElement {
            if element == "name" {
                let parsedName = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !parsedName.isEmpty { currentName = parsedName }
            } else if element == "coordinates" {
                let positions = parseCoordinates(textBuffer)
                switch geometryStack.last {
                case "point":
                    if let position = positions.first {
                        appendFeature(type: "Point", coordinates: position)
                    }
                case "linestring":
                    if positions.count >= 2 {
                        appendFeature(type: "LineString", coordinates: .array(positions))
                    }
                case "polygon":
                    if positions.count >= 4 {
                        if currentRingIsInner {
                            polygonRings.append(positions)
                        } else {
                            polygonRings.insert(positions, at: 0)
                        }
                    }
                default:
                    break
                }
            }
            activeElement = nil
            textBuffer = ""
        }

        if element == "outerboundaryis" || element == "innerboundaryis" {
            ringIsActive = false
        }
        if element == "polygon" {
            if let outer = polygonRings.first {
                appendFeature(type: "Polygon", coordinates: .array(polygonRings.map { .array($0) }))
            }
            polygonRings = []
            _ = geometryStack.popLast()
        } else if element == "point" || element == "linestring" {
            _ = geometryStack.popLast()
        }
        if element == "placemark" {
            insidePlacemark = false
            geometryStack = []
            activeElement = nil
            polygonRings = []
        }
    }

    private func appendFeature(type: String, coordinates: JSONValue) {
        let geometry = GeoJSONGeometry(type: type, coordinates: coordinates)
        features.append(GeoJSONFeature(
            geometry: geometry,
            properties: ["name": .string(currentName)]
        ))
    }

    private func localName(_ value: String) -> String {
        value.split(separator: ":").last.map(String.init)?.lowercased() ?? value.lowercased()
    }

    private func parseCoordinates(_ value: String) -> [JSONValue] {
        value.split(whereSeparator: \.isWhitespace).compactMap { tuple in
            let numbers = tuple.split(separator: ",").compactMap { Double($0) }
            guard numbers.count >= 2,
                  numbers[0].isFinite, numbers[1].isFinite,
                  (-180.0...180.0).contains(numbers[0]),
                  (-90.0...90.0).contains(numbers[1]) else { return nil }
            if numbers.count >= 3 {
                return .array([.number(numbers[0]), .number(numbers[1]), .number(numbers[2])])
            }
            return .array([.number(numbers[0]), .number(numbers[1])])
        }
    }
}
