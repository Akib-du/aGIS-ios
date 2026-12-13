import Foundation
import CGDAL
import GISTools

enum RasterZonalStatisticsError: LocalizedError {
    case noPolygonFeatures
    case cannotOpenRaster
    case invalidBand
    case unsupportedRasterGrid
    case readFailed
    case noPixelsInZone

    var errorDescription: String? {
        switch self {
        case .noPolygonFeatures:
            return "The selected vector layer contains no Polygon or MultiPolygon features."
        case .cannotOpenRaster:
            return "GDAL could not open the raster cache."
        case .invalidBand:
            return "The selected raster band does not exist."
        case .unsupportedRasterGrid:
            return "Zonal Statistics currently requires a north-up EPSG:3857 raster cache."
        case .readFailed:
            return "GDAL could not read a raster window for a zone."
        case .noPixelsInZone:
            return "No valid raster pixels intersected the selected polygon zones."
        }
    }
}

private struct ZonalPoint {
    let x: Double
    let y: Double
}

private struct ZonalRing {
    let points: [ZonalPoint]
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double

    init?(_ coordinates: JSONValue) {
        guard let positions = coordinates.arrayValue else { return nil }
        let points = positions.compactMap { position -> ZonalPoint? in
            guard let pair = position.arrayValue,
                  pair.count >= 2,
                  let longitude = pair[0].numberValue,
                  let latitude = pair[1].numberValue,
                  longitude.isFinite, latitude.isFinite else { return nil }
            let projected = Coordinate3D(
                latitude: latitude,
                longitude: longitude
            ).projected(to: .epsg3857)
            guard projected.x.isFinite, projected.y.isFinite else { return nil }
            return ZonalPoint(x: projected.x, y: projected.y)
        }
        guard points.count >= 4,
              let minX = points.map(\.x).min(),
              let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(),
              let maxY = points.map(\.y).max() else { return nil }
        self.points = points
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    func contains(x: Double, y: Double) -> Bool {
        guard x >= minX, x <= maxX, y >= minY, y <= maxY else { return false }
        var inside = false
        var previous = points.count - 1
        for current in points.indices {
            let a = points[current]
            let b = points[previous]
            let crosses = (a.y > y) != (b.y > y)
            if crosses {
                let denominator = b.y - a.y
                let intersectionX = (b.x - a.x) * (y - a.y) / denominator + a.x
                if x < intersectionX { inside.toggle() }
            }
            previous = current
        }
        return inside
    }
}

private struct ZonalPolygon {
    let exterior: ZonalRing
    let holes: [ZonalRing]

    func contains(x: Double, y: Double) -> Bool {
        guard exterior.contains(x: x, y: y) else { return false }
        return !holes.contains(where: { $0.contains(x: x, y: y) })
    }
}

private enum ZonalGeometryParser {
    static func polygons(in geometry: GeoJSONGeometry?) -> [ZonalPolygon] {
        guard let geometry else { return [] }
        switch geometry.type {
        case "Polygon":
            guard let rings = geometry.coordinates?.arrayValue,
                  let exteriorValue = rings.first,
                  let exterior = ZonalRing(exteriorValue) else { return [] }
            let holes = rings.dropFirst().compactMap(ZonalRing.init)
            return [ZonalPolygon(exterior: exterior, holes: holes)]
        case "MultiPolygon":
            return (geometry.coordinates?.arrayValue ?? []).compactMap { polygon in
                guard let rings = polygon.arrayValue,
                      let exteriorValue = rings.first,
                      let exterior = ZonalRing(exteriorValue) else { return nil }
                let holes = rings.dropFirst().compactMap(ZonalRing.init)
                return ZonalPolygon(exterior: exterior, holes: holes)
            }
        case "GeometryCollection":
            return (geometry.geometries ?? []).flatMap {
                polygons(in: $0)
            }
        default:
            return []
        }
    }
}

enum RasterZonalStatisticsService {
    static func calculate(
        features: [GeoJSONFeature],
        rasterURL: URL,
        bandNumber: Int
    ) throws -> [GeoJSONFeature] {
        guard !features.isEmpty else { throw RasterZonalStatisticsError.noPolygonFeatures }
        guard let dataset = GDALOpen(rasterURL.path, GA_ReadOnly) else {
            throw RasterZonalStatisticsError.cannotOpenRaster
        }
        defer { GDALClose(dataset) }

        let width = Int(GDALGetRasterXSize(dataset))
        let height = Int(GDALGetRasterYSize(dataset))
        guard width > 0, height > 0,
              bandNumber >= 1,
              bandNumber <= Int(GDALGetRasterCount(dataset)),
              let band = GDALGetRasterBand(dataset, Int32(bandNumber)) else {
            throw RasterZonalStatisticsError.invalidBand
        }

        var transform = [Double](repeating: 0, count: 6)
        guard GDALGetGeoTransform(dataset, &transform) == CE_None,
              transform[1] > 0,
              transform[5] < 0,
              abs(transform[2]) < 1e-10,
              abs(transform[4]) < 1e-10 else {
            throw RasterZonalStatisticsError.unsupportedRasterGrid
        }
        let projectionPointer = GDALGetProjectionRef(dataset)
        let projectionWKT = projectionPointer.map { String(cString: $0) } ?? ""
        guard projectionWKT.contains("3857") || projectionWKT.localizedCaseInsensitiveContains("Pseudo-Mercator") else {
            throw RasterZonalStatisticsError.unsupportedRasterGrid
        }

        var hasNoData: Int32 = 0
        let noData = Float(GDALGetRasterNoDataValue(band, &hasNoData))
        var output = features
        var zonesWithPixels = 0

        for featureIndex in output.indices {
            let polygons = ZonalGeometryParser.polygons(in: output[featureIndex].geometry)
            guard !polygons.isEmpty else { continue }

            let minX = polygons.map { $0.exterior.minX }.min() ?? 0
            let minY = polygons.map { $0.exterior.minY }.min() ?? 0
            let maxX = polygons.map { $0.exterior.maxX }.max() ?? 0
            let maxY = polygons.map { $0.exterior.maxY }.max() ?? 0

            let columnStart = max(0, Int(floor((minX - transform[0]) / transform[1])))
            let columnEnd = min(width, Int(ceil((maxX - transform[0]) / transform[1])))
            let rowStart = max(0, Int(floor((maxY - transform[3]) / transform[5])))
            let rowEnd = min(height, Int(ceil((minY - transform[3]) / transform[5])))
            guard columnEnd > columnStart, rowEnd > rowStart else { continue }

            var count = 0
            var sum = 0.0
            var sumSquares = 0.0
            var minimum = Double.greatestFiniteMagnitude
            var maximum = -Double.greatestFiniteMagnitude
            let windowWidth = columnEnd - columnStart

            for row in rowStart..<rowEnd {
                var values = [Float](repeating: 0, count: windowWidth)
                let status = values.withUnsafeMutableBufferPointer { pointer in
                    GDALRasterIO(
                        band, GF_Read,
                        Int32(columnStart), Int32(row), Int32(windowWidth), 1,
                        pointer.baseAddress, Int32(windowWidth), 1,
                        GDT_Float32, 0, 0
                    )
                }
                guard status == CE_None else { throw RasterZonalStatisticsError.readFailed }

                let y = transform[3] + (Double(row) + 0.5) * transform[5]
                for localColumn in 0..<windowWidth {
                    let value = values[localColumn]
                    guard value.isFinite, hasNoData == 0 || value != noData else { continue }
                    let x = transform[0] + (Double(columnStart + localColumn) + 0.5) * transform[1]
                    guard polygons.contains(where: { $0.contains(x: x, y: y) }) else { continue }
                    let numeric = Double(value)
                    count += 1
                    sum += numeric
                    sumSquares += numeric * numeric
                    minimum = min(minimum, numeric)
                    maximum = max(maximum, numeric)
                }
            }

            guard count > 0 else { continue }
            zonesWithPixels += 1
            let mean = sum / Double(count)
            let variance = max(0, (sumSquares / Double(count)) - (mean * mean))
            var properties = output[featureIndex].properties ?? [:]
            properties["z_count"] = .number(Double(count))
            properties["z_sum"] = .number(sum)
            properties["z_mean"] = .number(mean)
            properties["z_min"] = .number(minimum)
            properties["z_max"] = .number(maximum)
            properties["z_std"] = .number(sqrt(variance))
            output[featureIndex].properties = properties
        }

        guard zonesWithPixels > 0 else { throw RasterZonalStatisticsError.noPixelsInZone }
        return output
    }
}
