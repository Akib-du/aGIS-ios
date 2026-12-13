import Foundation
import UniformTypeIdentifiers
import SwiftUI
import ZIPFoundation

struct GISProject: Codable {
    var format: String = "agis-project"
    var version: Int = 2
    var name: String
    var layers: [GISProjectLayer]
    var activeLayerID: String?
    var mapView: GISMapView = GISMapView()

    static let currentVersion = 2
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
    var sourceRelativePath: String?
    var rasterCacheRelativePath: String?
    var rasterOpacity: Double? = nil
}

struct GISPlacemark: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var latitude: Double
    var longitude: Double

    init(
        id: String = UUID().uuidString,
        name: String,
        latitude: Double,
        longitude: Double
    ) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
    }
}

struct GISMapView: Codable {
    var latitude: Double
    var longitude: Double
    var zoom: Double
    var basemap: String
    var placemarks: [GISPlacemark]

    init(
        latitude: Double = 23.8103,
        longitude: Double = 90.4125,
        zoom: Double = 6,
        basemap: String = "standard",
        placemarks: [GISPlacemark] = []
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.zoom = zoom
        self.basemap = basemap
        self.placemarks = placemarks
    }

    private enum CodingKeys: String, CodingKey {
        case latitude, longitude, zoom, basemap, placemarks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        latitude = try container.decodeIfPresent(Double.self, forKey: .latitude) ?? 23.8103
        longitude = try container.decodeIfPresent(Double.self, forKey: .longitude) ?? 90.4125
        zoom = try container.decodeIfPresent(Double.self, forKey: .zoom) ?? 6
        basemap = try container.decodeIfPresent(String.self, forKey: .basemap) ?? "standard"
        placemarks = try container.decodeIfPresent([GISPlacemark].self, forKey: .placemarks) ?? []
    }
}

struct DecodedGISProject {
    let project: GISProject
    let dataDirectory: URL?
}

enum GISProjectBundleError: LocalizedError {
    case noProjectManifest
    case unsafeArchiveEntry(String)
    case invalidFormat

    var errorDescription: String? {
        switch self {
        case .noProjectManifest:
            return "The aGIS project archive does not contain project.json."
        case .unsafeArchiveEntry(let path):
            return "The project contains an unsafe archive path: \(path)"
        case .invalidFormat:
            return "The selected file is not a supported aGIS project."
        }
    }
}

enum GISProjectBundleService {
    static func encode(
        project: GISProject,
        sourceURLs: [String: URL],
        rasterCacheURLs: [String: URL]
    ) throws -> Data {
        let temporaryFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("aGIS_Project_\(UUID().uuidString)", isDirectory: true)
        let archiveURL = temporaryFolder.appendingPathComponent("project.agis")
        let manifestURL = temporaryFolder.appendingPathComponent("project.json")
        defer { try? FileManager.default.removeItem(at: temporaryFolder) }

        try FileManager.default.createDirectory(at: temporaryFolder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(project).write(to: manifestURL, options: .atomic)

        let archive = try Archive(url: archiveURL, accessMode: .create)
        try archive.addEntry(with: "project.json", fileURL: manifestURL)

        for layer in project.layers {
            guard let sourceURL = sourceURLs[layer.id] else { continue }
            try addDataset(
                sourceURL,
                to: archive,
                archivePrefix: "Data/\(safeID(layer.id))/source"
            )
            if let cacheURL = rasterCacheURLs[layer.id] {
                try addDataset(
                    cacheURL,
                    to: archive,
                    archivePrefix: "Data/\(safeID(layer.id))/cache"
                )
            }
        }

        return try Data(contentsOf: archiveURL)
    }

    static func decode(_ data: Data) throws -> DecodedGISProject {
        // Read the original JSON-only project format for backward compatibility.
        if let legacy = try? JSONDecoder().decode(GISProject.self, from: data),
           legacy.format == "agis-project",
           legacy.version <= GISProject.currentVersion {
            return DecodedGISProject(project: legacy, dataDirectory: nil)
        }

        let temporaryArchive = FileManager.default.temporaryDirectory
            .appendingPathComponent("aGIS_Open_\(UUID().uuidString).agis")
        try data.write(to: temporaryArchive, options: .atomic)
        defer { try? FileManager.default.removeItem(at: temporaryArchive) }

        let archive = try Archive(url: temporaryArchive, accessMode: .read)
        guard let manifest = archive["project.json"] else {
            throw GISProjectBundleError.noProjectManifest
        }
        var manifestData = Data()
        _ = try archive.extract(manifest) { manifestData.append($0) }
        let project = try JSONDecoder().decode(GISProject.self, from: manifestData)
        guard project.format == "agis-project", project.version <= GISProject.currentVersion else {
            throw GISProjectBundleError.invalidFormat
        }

        let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("aGIS_Projects", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        for entry in archive where entry.type == .file && entry.path.hasPrefix("Data/") {
            let components = entry.path.split(separator: "/").map(String.init)
            guard components.first == "Data",
                  !components.contains(".."),
                  !components.contains(".") else {
                throw GISProjectBundleError.unsafeArchiveEntry(entry.path)
            }
            let destination = components.reduce(root) {
                $0.appendingPathComponent($1, isDirectory: false)
            }
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            _ = try archive.extract(entry, to: destination)
        }
        return DecodedGISProject(project: project, dataDirectory: root)
    }

    static func resolve(_ relativePath: String?, under root: URL?) -> URL? {
        guard let relativePath, let root else { return nil }
        let components = relativePath.split(separator: "/").map(String.init)
        guard components.first == "Data",
              !components.contains(".."),
              !components.contains(".") else { return nil }
        return components.reduce(root) { $0.appendingPathComponent($1) }
    }

    private static func addDataset(
        _ url: URL,
        to archive: Archive,
        archivePrefix: String
    ) throws {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }

        if isDirectory.boolValue {
            guard let enumerator = manager.enumerator(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { return }
            for case let fileURL as URL in enumerator {
                let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
                guard values.isRegularFile == true else { continue }
                let relative = String(fileURL.path.dropFirst(url.path.count + 1))
                let path = "\(archivePrefix)/\(safeArchivePath(url.lastPathComponent))/\(safeArchivePath(relative))"
                try archive.addEntry(with: path, fileURL: fileURL)
            }
            return
        }

        if url.pathExtension.lowercased() == "shp" {
            let stem = url.deletingPathExtension().lastPathComponent.lowercased()
            let parent = url.deletingLastPathComponent()
            let companions = try manager.contentsOfDirectory(
                at: parent,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
            for fileURL in companions {
                let ext = fileURL.pathExtension.lowercased()
                let candidateStem = fileURL.deletingPathExtension().lastPathComponent.lowercased()
                if candidateStem == stem && ["shp", "shx", "dbf", "prj", "cpg"].contains(ext) {
                    let path = "\(archivePrefix)/\(safeArchivePath(fileURL.lastPathComponent))"
                    try archive.addEntry(with: path, fileURL: fileURL)
                }
            }
        } else {
            let path = "\(archivePrefix)/\(safeArchivePath(url.lastPathComponent))"
            try archive.addEntry(with: path, fileURL: url)
        }
    }

    private static func safeID(_ value: String) -> String {
        value.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
    }

    private static func safeArchivePath(_ value: String) -> String {
        value.split(separator: "/")
            .filter { $0 != "." && $0 != ".." }
            .map(String.init)
            .joined(separator: "/")
    }
}

struct GISProjectDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data, .json] }
    var project: GISProject
    var sourceURLs: [String: URL]
    var rasterCacheURLs: [String: URL]

    init(
        project: GISProject,
        sourceURLs: [String: URL] = [:],
        rasterCacheURLs: [String: URL] = [:]
    ) {
        self.project = project
        self.sourceURLs = sourceURLs
        self.rasterCacheURLs = rasterCacheURLs
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let decoded = try GISProjectBundleService.decode(data)
        project = decoded.project
        sourceURLs = [:]
        rasterCacheURLs = [:]
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = try GISProjectBundleService.encode(
            project: project,
            sourceURLs: sourceURLs,
            rasterCacheURLs: rasterCacheURLs
        )
        return FileWrapper(regularFileWithContents: data)
    }
}
