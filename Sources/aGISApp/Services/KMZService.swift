import Foundation
import ZIPFoundation

enum KMZError: LocalizedError {
    case archiveHasNoKML
    case invalidArchive

    var errorDescription: String? {
        switch self {
        case .archiveHasNoKML: return "The KMZ archive does not contain a KML document."
        case .invalidArchive: return "The KMZ archive could not be opened."
        }
    }
}

enum KMZService {
    static func decode(from url: URL) throws -> [GeoJSONFeature] {
        let archive = try Archive(url: url, accessMode: .read)
        guard let entry = archive.first(where: {
            $0.type == .file && $0.path.lowercased().hasSuffix(".kml")
        }) else {
            throw KMZError.archiveHasNoKML
        }
        var data = Data()
        _ = try archive.extract(entry) { chunk in
            data.append(chunk)
        }
        return try KMLService.decode(data)
    }

    static func encode(_ features: [GeoJSONFeature]) throws -> Data {
        let kmlData = try KMLService.encode(features)
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("aGIS_KMZ_\(UUID().uuidString)", isDirectory: true)
        let kmlURL = folder.appendingPathComponent("doc.kml")
        let zipURL = folder.appendingPathComponent("export.zip")
        defer { try? FileManager.default.removeItem(at: folder) }

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try kmlData.write(to: kmlURL, options: .atomic)
        try FileManager.default.zipItem(at: kmlURL, to: zipURL, shouldKeepParent: false)
        return try Data(contentsOf: zipURL)
    }
}
