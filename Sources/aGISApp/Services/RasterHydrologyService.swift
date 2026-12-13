import Foundation
import CGDAL

enum HydrologyRasterIndex: String, CaseIterable, Identifiable {
    case twi = "Topographic Wetness Index (TWI)"
    case spi = "Stream Power Index (SPI)"
    var id: String { rawValue }
}

enum RasterHydrologyError: LocalizedError {
    case cannotOpenInput
    case invalidBand
    case invalidCellSize
    case gridsDoNotMatch
    case readFailed
    case createFailed
    case writeFailed
    case invalidValues

    var errorDescription: String? {
        switch self {
        case .cannotOpenInput:
            return "Could not open the slope or flow-accumulation raster."
        case .invalidBand:
            return "A selected raster band does not exist."
        case .invalidCellSize:
            return "Cell size must be a finite positive value in metres."
        case .gridsDoNotMatch:
            return "Slope and flow-accumulation rasters must have matching dimensions, geotransform and CRS. Align them before running TWI/SPI."
        case .readFailed:
            return "GDAL could not read an input raster block."
        case .createFailed:
            return "GDAL could not create the hydrology output GeoTIFF."
        case .writeFailed:
            return "GDAL could not write the hydrology output block."
        case .invalidValues:
            return "The input rasters contain no valid aligned cells."
        }
    }
}

enum RasterHydrologyService {
    static func calculate(
        slopeURL: URL,
        flowAccumulationURL: URL,
        outputURL: URL,
        slopeBandNumber: Int,
        accumulationBandNumber: Int,
        cellSizeMeters: Double,
        index: HydrologyRasterIndex
    ) throws {
        guard cellSizeMeters.isFinite, cellSizeMeters > 0 else {
            throw RasterHydrologyError.invalidCellSize
        }
        guard let slopeDataset = GDALOpen(slopeURL.path, GA_ReadOnly) else {
            throw RasterHydrologyError.cannotOpenInput
        }
        defer { GDALClose(slopeDataset) }
        guard let accumulationDataset = GDALOpen(flowAccumulationURL.path, GA_ReadOnly) else {
            throw RasterHydrologyError.cannotOpenInput
        }
        defer { GDALClose(accumulationDataset) }

        let width = Int(GDALGetRasterXSize(slopeDataset))
        let height = Int(GDALGetRasterYSize(slopeDataset))
        guard width > 0, height > 0,
              Int(GDALGetRasterXSize(accumulationDataset)) == width,
              Int(GDALGetRasterYSize(accumulationDataset)) == height else {
            throw RasterHydrologyError.gridsDoNotMatch
        }

        let slopeProjectionPointer = GDALGetProjectionRef(slopeDataset)
        let accumulationProjectionPointer = GDALGetProjectionRef(accumulationDataset)
        let slopeProjection = slopeProjectionPointer.map { String(cString: $0) } ?? ""
        let accumulationProjection = accumulationProjectionPointer.map { String(cString: $0) } ?? ""
        guard slopeProjection == accumulationProjection else {
            throw RasterHydrologyError.gridsDoNotMatch
        }

        var geotransform = [Double](repeating: 0, count: 6)
        var accumulationTransform = [Double](repeating: 0, count: 6)
        guard GDALGetGeoTransform(slopeDataset, &geotransform) == CE_None,
              GDALGetGeoTransform(accumulationDataset, &accumulationTransform) == CE_None,
              zip(geotransform, accumulationTransform).allSatisfy({ abs($0 - $1) < 1e-8 }) else {
            throw RasterHydrologyError.gridsDoNotMatch
        }

        guard slopeBandNumber >= 1,
              slopeBandNumber <= Int(GDALGetRasterCount(slopeDataset)),
              accumulationBandNumber >= 1,
              accumulationBandNumber <= Int(GDALGetRasterCount(accumulationDataset)),
              let slopeBand = GDALGetRasterBand(slopeDataset, Int32(slopeBandNumber)),
              let accumulationBand = GDALGetRasterBand(accumulationDataset, Int32(accumulationBandNumber)) else {
            throw RasterHydrologyError.invalidBand
        }

        var hasSlopeNoData: Int32 = 0
        var hasAccumulationNoData: Int32 = 0
        let slopeNoData = Float(GDALGetRasterNoDataValue(slopeBand, &hasSlopeNoData))
        let accumulationNoData = Float(GDALGetRasterNoDataValue(accumulationBand, &hasAccumulationNoData))

        guard let driver = "GTiff".withCString({ GDALGetDriverByName($0) }) else {
            throw RasterHydrologyError.createFailed
        }
        try? FileManager.default.removeItem(at: outputURL)
        let output = outputURL.path.withCString {
            GDALCreate(driver, $0, Int32(width), Int32(height), 1, GDT_Float32, nil)
        }
        guard let output else { throw RasterHydrologyError.createFailed }
        defer { GDALClose(output) }

        GDALSetGeoTransform(output, &geotransform)
        if let slopeProjectionPointer {
            GDALSetProjection(output, slopeProjectionPointer)
        }
        guard let outputBand = GDALGetRasterBand(output, 1) else {
            throw RasterHydrologyError.createFailed
        }
        let outputNoData = Float(-9999)
        GDALSetRasterNoDataValue(outputBand, Double(outputNoData))
        let description = index == .twi
            ? "Topographic Wetness Index: ln((flow accumulation × cell size) / tan(slope))"
            : "Stream Power Index: (flow accumulation × cell size) × tan(slope)"
        description.withCString { GDALSetDescription(outputBand, $0) }

        var validCells = 0
        let rowBlock = 256
        var row = 0
        while row < height {
            let rows = min(rowBlock, height - row)
            let count = width * rows
            var slopeValues = [Float](repeating: 0, count: count)
            var accumulationValues = [Float](repeating: 0, count: count)

            let slopeStatus = slopeValues.withUnsafeMutableBufferPointer { pointer in
                GDALRasterIO(
                    slopeBand, GF_Read, 0, Int32(row), Int32(width), Int32(rows),
                    pointer.baseAddress, Int32(width), Int32(rows), GDT_Float32, 0, 0
                )
            }
            let accumulationStatus = accumulationValues.withUnsafeMutableBufferPointer { pointer in
                GDALRasterIO(
                    accumulationBand, GF_Read, 0, Int32(row), Int32(width), Int32(rows),
                    pointer.baseAddress, Int32(width), Int32(rows), GDT_Float32, 0, 0
                )
            }
            guard slopeStatus == CE_None, accumulationStatus == CE_None else {
                throw RasterHydrologyError.readFailed
            }

            var outputValues = [Float](repeating: outputNoData, count: count)
            for cellIndex in 0..<count {
                let slopeDegrees = slopeValues[cellIndex]
                let accumulation = accumulationValues[cellIndex]
                guard slopeDegrees.isFinite,
                      accumulation.isFinite,
                      hasSlopeNoData == 0 || slopeDegrees != slopeNoData,
                      hasAccumulationNoData == 0 || accumulation != accumulationNoData,
                      (0...89.9).contains(Double(slopeDegrees)),
                      accumulation >= 0 else {
                    continue
                }

                let tangent = max(tan(Double(slopeDegrees) * .pi / 180), 1e-6)
                let specificCatchmentArea = max(Double(accumulation) * cellSizeMeters, 1e-6)
                let value = index == .twi
                    ? log(specificCatchmentArea / tangent)
                    : specificCatchmentArea * tangent
                guard value.isFinite, abs(value) <= Double(Float.greatestFiniteMagnitude) else { continue }
                outputValues[cellIndex] = Float(value)
                validCells += 1
            }

            let writeStatus = outputValues.withUnsafeMutableBufferPointer { pointer in
                GDALRasterIO(
                    outputBand, GF_Write, 0, Int32(row), Int32(width), Int32(rows),
                    pointer.baseAddress, Int32(width), Int32(rows), GDT_Float32, 0, 0
                )
            }
            guard writeStatus == CE_None else { throw RasterHydrologyError.writeFailed }
            row += rows
        }

        guard validCells > 0 else { throw RasterHydrologyError.invalidValues }
        GDALFlushCache(output)
    }
}
