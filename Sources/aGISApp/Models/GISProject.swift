import Foundation
import UniformTypeIdentifiers
import SwiftUI

struct GISProject: Codable {
    var format: String = "agis-project"
    var version: Int = 1
    var name: String
    var layers: [GISProjectLayer]
    var activeLayerID: String?
    var mapView: GISMapView = GISMapView()

    static let currentVersion = 1
}

struct GISProjectLayer: Codable, Identifiable {
    var id: String
    var name: String
    var kind: String
    var visible: Bool
    var colorHex: String
    var features: [GeoJSONFeature]
    var sourceFilename: String?
    var crs: String = "EPSG:4326"
}

struct GISMapView: Codable {
    var latitude: Double = 23.8103
    var longitude: Double = 90.4125
    var zoom: Double = 6
    var basemap: String = "standard"
}

struct GISProjectDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .data] }
    var project: GISProject

    init(project: GISProject) {
        self.project = project
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let decoded = try JSONDecoder().decode(GISProject.self, from: data)
        guard decoded.format == "agis-project", decoded.version <= GISProject.currentVersion else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        self.project = decoded
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(project)
        return FileWrapper(regularFileWithContents: data)
    }
}
