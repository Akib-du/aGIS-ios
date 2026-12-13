import Foundation

enum KMLError: LocalizedError {
    case invalidDocument
    case noSupportedFeatures

    var errorDescription: String? {
        switch self {
        case .invalidDocument: return "The selected KML document could not be parsed."
        case .noSupportedFeatures: return "No supported Point or LineString placemarks were found in this KML file."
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
        var placemarks: [String] = []
        for feature in features {
            guard let geometry = feature.geometry,
                  let nameValue = feature.properties?["name"] ?? feature.properties?["Name"] else {
                continue
            }
            let name = xmlEscape(nameValue.displayString)
            switch geometry.type {
            case "Point":
                guard let position = geometry.coordinates?.arrayValue,
                      position.count >= 2,
                      let longitude = position[0].numberValue,
                      let latitude = position[1].numberValue else { continue }
                placemarks.append("""
                <Placemark><name>\(name)</name><Point><coordinates>\(coordinate(longitude, latitude))</coordinates></Point></Placemark>
                """)
            case "LineString":
                guard let positions = geometry.coordinates?.arrayValue else { continue }
                let coordinates = positions.compactMap { position -> String? in
                    guard let pair = position.arrayValue, pair.count >= 2,
                          let longitude = pair[0].numberValue,
                          let latitude = pair[1].numberValue else { return nil }
                    return coordinate(longitude, latitude)
                }.joined(separator: " ")
                guard !coordinates.isEmpty else { continue }
                placemarks.append("""
                <Placemark><name>\(name)</name><LineString><tessellate>1</tessellate><coordinates>\(coordinates)</coordinates></LineString></Placemark>
                """)
            default:
                continue
            }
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

    private static func coordinate(_ longitude: Double, _ latitude: Double) -> String {
        String(format: "%.8f,%.8f,0", locale: Locale(identifier: "en_US_POSIX"), longitude, latitude)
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
    private var currentGeometryType: String?
    private var activeElement: String?
    private var textBuffer = ""

    private(set) var features: [GeoJSONFeature] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        let element = localName(elementName)
        switch element {
        case "placemark":
            insidePlacemark = true
            currentName = ""
            currentGeometryType = nil
        case "point":
            if insidePlacemark { currentGeometryType = "Point" }
        case "linestring":
            if insidePlacemark { currentGeometryType = "LineString" }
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
        guard activeElement != nil else { return }
        textBuffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let element = localName(elementName)
        if element == activeElement {
            if element == "name" {
                currentName = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            } else if element == "coordinates" {
                let positions = parseCoordinates(textBuffer)
                if currentGeometryType == "Point", let first = positions.first {
                    features.append(GeoJSONFeature(
                        geometry: GeoJSONGeometry(type: "Point", coordinates: .array(first))
                    , properties: ["name": .string(currentName)]))
                    currentGeometryType = nil
                } else if currentGeometryType == "LineString", positions.count >= 2 {
                    features.append(GeoJSONFeature(
                        geometry: GeoJSONGeometry(type: "LineString", coordinates: .array(positions))
                    , properties: ["name": .string(currentName)]))
                    currentGeometryType = nil
                }
            }
            activeElement = nil
            textBuffer = ""
        }

        if element == "placemark" {
            insidePlacemark = false
            currentGeometryType = nil
            activeElement = nil
        }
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
            return .array([.number(numbers[0]), .number(numbers[1])])
        }
    }
}
