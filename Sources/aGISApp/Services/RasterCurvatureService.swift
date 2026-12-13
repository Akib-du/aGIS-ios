import Foundation
import CGDAL

enum RasterCurvatureType: String, CaseIterable, Identifiable {
    case profile = "Profile curvature"
    case plan = "Plan curvature"
    var id: String { rawValue }
}

enum RasterCurvatureError: LocalizedError {
    case cannotOpen
    case invalidBand
    case unsupportedGrid
    case readFailed
    case createFailed
    case writeFailed
    case noValidCells

    var errorDescription: String? {
        switch self {
        case .cannotOpen:
            return "GDAL could not open the selected elevation raster."
        case .invalidBand:
            return "The elevation raster does not contain the selected band."
        case .unsupportedGrid:
            return "Curvature requires a north-up raster with non-zero pixel size. Reproject/align the DEM to a suitable projected CRS in metres first."
        case .readFailed:
            return "GDAL could not read an elevation row."
        case .createFailed:
            return "GDAL could not create the curvature GeoTIFF."
        case .writeFailed:
            return "GDAL could not write the curvature output."
        case .noValidCells:
            return "No valid 3×3 elevation neighbourhoods were found."
        }
    }
}

enum RasterCurvatureService {
    /// Computes profile or plan curvature from a 3×3 elevation neighbourhood.
    /// Pixel dimensions are taken from the raster geotransform; input should be
    /// a projected DEM whose X/Y units are metres.
    static func calculate(
        sourceURL: URL,
        outputURL: URL,
        bandNumber: Int,
        type: RasterCurvatureType
    ) throws {
        guard let source = GDALOpen(sourceURL.path, GA_ReadOnly) else {
            throw RasterCurvatureError.cannotOpen
        }
        defer { GDALClose(source) }

        let width = Int(GDALGetRasterXSize(source))
        let height = Int(GDALGetRasterYSize(source))
        guard width >= 3, height >= 3,
              bandNumber >= 1,
              bandNumber <= Int(GDALGetRasterCount(source)),
              let sourceBand = GDALGetRasterBand(source, Int32(bandNumber)) else {
            throw RasterCurvatureError.invalidBand
        }

        var transform = [Double](repeating: 0, count: 6)
        guard GDALGetGeoTransform(source, &transform) == CE_None else {
            throw RasterCurvatureError.unsupportedGrid
        }
        let dx = abs(transform[1])
        let dy = abs(transform[5])
        guard dx.isFinite, dy.isFinite, dx > 0, dy > 0,
              abs(transform[2]) < 1e-10,
              abs(transform[4]) < 1e-10 else {
            throw RasterCurvatureError.unsupportedGrid
        }

        var hasNoData: Int32 = 0
        let noData = Float(GDALGetRasterNoDataValue(sourceBand, &hasNoData))
        let projection = GDALGetProjectionRef(source)

        guard let driver = "GTiff".withCString({ GDALGetDriverByName($0) }) else {
            throw RasterCurvatureError.createFailed
        }
        try? FileManager.default.removeItem(at: outputURL)
        let output = outputURL.path.withCString {
            GDALCreate(driver, $0, Int32(width), Int32(height), 1, GDT_Float32, nil)
        }
        guard let output else { throw RasterCurvatureError.createFailed }
        defer { GDALClose(output) }

        GDALSetGeoTransform(output, &transform)
        if let projection { GDALSetProjection(output, projection) }
        guard let outputBand = GDALGetRasterBand(output, 1) else {
            throw RasterCurvatureError.createFailed
        }
        let outputNoData: Float = -9999
        GDALSetRasterNoDataValue(outputBand, Double(outputNoData))
        type.rawValue.withCString { GDALSetDescription(outputBand, $0) }

        var north = [Float](repeating: 0, count: width)
        var middle = [Float](repeating: 0, count: width)
        var south = [Float](repeating: 0, count: width)
        var validCells = 0

        for row in 1..<(height - 1) {
            let rows = [row - 1, row, row + 1]
            let buffers = [north, middle, south]
            var rowBuffers = buffers
            for index in 0..<3 {
                let status = rowBuffers[index].withUnsafeMutableBufferPointer { pointer in
                    GDALRasterIO(
                        sourceBand, GF_Read,
                        0, Int32(rows[index]), Int32(width), 1,
                        pointer.baseAddress, Int32(width), 1,
                        GDT_Float32, 0, 0
                    )
                }
                guard status == CE_None else { throw RasterCurvatureError.readFailed }
            }
            north = rowBuffers[0]
            middle = rowBuffers[1]
            south = rowBuffers[2]

            var outputValues = [Float](repeating: outputNoData, count: width)
            for column in 1..<(width - 1) {
                let neighbourhood = [
                    north[column - 1], north[column], north[column + 1],
                    middle[column - 1], middle[column], middle[column + 1],
                    south[column - 1], south[column], south[column + 1]
                ]
                guard neighbourhood.allSatisfy({
                    $0.isFinite && (hasNoData == 0 || $0 != noData)
                }) else { continue }

                let northWest = Double(north[column - 1])
                let northCenter = Double(north[column])
                let northEast = Double(north[column + 1])
                let west = Double(middle[column - 1])
                let center = Double(middle[column])
                let east = Double(middle[column + 1])
                let southWest = Double(south[column - 1])
                let southCenter = Double(south[column])
                let southEast = Double(south[column + 1])

                let p = (east - west) / (2 * dx)
                let q = (northCenter - southCenter) / (2 * dy)
                let r = (east - 2 * center + west) / (dx * dx)
                let t = (northCenter - 2 * center + southCenter) / (dy * dy)
                let secondCross = (northEast - northWest - southEast + southWest) / (4 * dx * dy)
                let gradientSquared = p * p + q * q
                guard gradientSquared > 1e-12 else { continue }

                let value: Double
                switch type {
                case .profile:
                    value = -(r * p * p + 2 * secondCross * p * q + t * q * q)
                        / (gradientSquared * pow(1 + gradientSquared, 1.5))
                case .plan:
                    value = (r * q * q - 2 * secondCross * p * q + t * p * p)
                        / pow(gradientSquared, 1.5)
                }
                guard value.isFinite, abs(value) < 1e6 else { continue }
                outputValues[column] = Float(value)
                validCells += 1
            }

            let writeStatus = outputValues.withUnsafeMutableBufferPointer { pointer in
                GDALRasterIO(
                    outputBand, GF_Write,
                    0, Int32(row), Int32(width), 1,
                    pointer.baseAddress, Int32(width), 1,
                    GDT_Float32, 0, 0
                )
            }
            guard writeStatus == CE_None else { throw RasterCurvatureError.writeFailed }
        }

        guard validCells > 0 else { throw RasterCurvatureError.noValidCells }
        GDALFlushCache(output)
    }
}
