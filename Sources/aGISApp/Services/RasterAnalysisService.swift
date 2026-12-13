import Foundation
import CGDAL

enum RasterSpectralIndex: String, CaseIterable, Identifiable {
    case ndvi = "NDVI"
    case ndbi = "NDBI"
    case savi = "SAVI"
    case ndwi = "NDWI"
    case mndwi = "MNDWI"

    var id: String { rawValue }
    var formula: String {
        switch self {
        case .ndvi: return "(NIR - Red) / (NIR + Red)"
        case .ndbi: return "(SWIR - NIR) / (SWIR + NIR)"
        case .savi: return "((NIR - Red) / (NIR + Red + L)) × (1 + L)"
        case .ndwi: return "(Green - NIR) / (Green + NIR)"
        case .mndwi: return "(Green - SWIR) / (Green + SWIR)"
        }
    }
}

enum RasterTerrainOperation: String, CaseIterable, Identifiable {
    case slope = "Slope"
    case aspect = "Aspect"
    case hillshade = "Hillshade"
    var id: String { rawValue }
}

enum RasterAnalysisError: LocalizedError {
    case cannotOpen
    case invalidBand
    case readFailed
    case createFailed
    case writeFailed
    case unsupportedBandCount

    var errorDescription: String? {
        switch self {
        case .cannotOpen: return "GDAL could not open the selected raster."
        case .invalidBand: return "A selected band number is outside the dataset's band range."
        case .readFailed: return "GDAL could not read the selected raster band."
        case .createFailed: return "GDAL could not create the output GeoTIFF."
        case .writeFailed: return "GDAL could not write the analysis result."
        case .unsupportedBandCount: return "The input dataset does not contain enough bands for this index."
        }
    }
}

enum RasterAnalysisService {
    /// Calculates a spectral index in row blocks to keep memory use bounded on iPhone/iPad.
    static func calculateIndex(
        sourceURL: URL,
        outputURL: URL,
        index: RasterSpectralIndex,
        redBand: Int,
        greenBand: Int,
        nirBand: Int,
        swirBand: Int,
        soilAdjustment: Double = 0.5
    ) throws {
        guard let source = GDALOpen(sourceURL.path, GA_ReadOnly) else {
            throw RasterAnalysisError.cannotOpen
        }
        defer { GDALClose(source) }

        let width = Int(GDALGetRasterXSize(source))
        let height = Int(GDALGetRasterYSize(source))
        let bandCount = Int(GDALGetRasterCount(source))
        guard width > 0, height > 0 else { throw RasterAnalysisError.cannotOpen }

        let requiredBands: [Int]
        switch index {
        case .ndvi: requiredBands = [redBand, nirBand]
        case .ndbi: requiredBands = [nirBand, swirBand]
        case .savi: requiredBands = [redBand, nirBand]
        case .ndwi: requiredBands = [greenBand, nirBand]
        case .mndwi: requiredBands = [greenBand, swirBand]
        }
        guard requiredBands.allSatisfy({ $0 >= 1 && $0 <= bandCount }) else {
            throw RasterAnalysisError.unsupportedBandCount
        }
        let uniqueRequiredBands = Array(Set(requiredBands)).sorted()
        if index == .savi && (!soilAdjustment.isFinite || soilAdjustment < 0 || soilAdjustment > 1) {
            throw RasterAnalysisError.invalidBand
        }

        var geotransform = [Double](repeating: 0, count: 6)
        let hasTransform = GDALGetGeoTransform(source, &geotransform) == CE_None
        let projection = GDALGetProjectionRef(source)

        let driver = "GTiff".withCString { GDALGetDriverByName($0) }
        guard let driver else { throw RasterAnalysisError.createFailed }
        try? FileManager.default.removeItem(at: outputURL)
        let output = outputURL.path.withCString {
            GDALCreate(driver, $0, Int32(width), Int32(height), 1, GDT_Float32, nil)
        }
        guard let output else { throw RasterAnalysisError.createFailed }
        defer { GDALClose(output) }

        if hasTransform { GDALSetGeoTransform(output, &geotransform) }
        if let projection { GDALSetProjection(output, projection) }
        guard let outputBand = GDALGetRasterBand(output, 1) else {
            throw RasterAnalysisError.createFailed
        }
        let noData = -9999.0
        GDALSetRasterNoDataValue(outputBand, noData)
        let creationDescription = "aGIS \(index.rawValue)"
        creationDescription.withCString { GDALSetDescription(outputBand, $0) }

        let bands = Dictionary(uniqueKeysWithValues: uniqueRequiredBands.map { number in
            (number, GDALGetRasterBand(source, Int32(number)))
        })
        var sourceNoData: [Int: Float] = [:]
        for bandNumber in uniqueRequiredBands {
            guard let band = bands[bandNumber] ?? nil else { throw RasterAnalysisError.invalidBand }
            var hasNoData: Int32 = 0
            let value = GDALGetRasterNoDataValue(band, &hasNoData)
            if hasNoData != 0 { sourceNoData[bandNumber] = Float(value) }
        }
        guard bands.values.allSatisfy({ $0 != nil }) else { throw RasterAnalysisError.invalidBand }

        let rowBlock = 256
        var row = 0
        while row < height {
            let rows = min(rowBlock, height - row)
            let count = width * rows
            var values: [Int: [Float]] = [:]

            for bandNumber in uniqueRequiredBands {
                guard let band = bands[bandNumber] ?? nil else { throw RasterAnalysisError.invalidBand }
                var buffer = [Float](repeating: 0, count: count)
                let status = buffer.withUnsafeMutableBufferPointer { ptr in
                    GDALRasterIO(
                        band, GF_Read,
                        0, Int32(row), Int32(width), Int32(rows),
                        ptr.baseAddress, Int32(width), Int32(rows),
                        GDT_Float32, 0, 0
                    )
                }
                guard status == CE_None else { throw RasterAnalysisError.readFailed }
                values[bandNumber] = buffer
            }

            let red = values[redBand]
            let green = values[greenBand]
            let nir = values[nirBand]
            let swir = values[swirBand]
            var result = [Float](repeating: Float(noData), count: count)

            for pixel in 0..<count {
                let a: Float
                let b: Float
                switch index {
                case .ndvi, .savi:
                    guard let red, let nir else { continue }
                    a = nir[pixel]; b = red[pixel]
                case .ndbi:
                    guard let nir, let swir else { continue }
                    a = swir[pixel]; b = nir[pixel]
                case .ndwi:
                    guard let green, let nir else { continue }
                    a = green[pixel]; b = nir[pixel]
                case .mndwi:
                    guard let green, let swir else { continue }
                    a = green[pixel]; b = swir[pixel]
                }

                guard a.isFinite, b.isFinite else { continue }
                let bandA: Int
                let bandB: Int
                switch index {
                case .ndvi, .savi: bandA = nirBand; bandB = redBand
                case .ndbi: bandA = swirBand; bandB = nirBand
                case .ndwi: bandA = greenBand; bandB = nirBand
                case .mndwi: bandA = greenBand; bandB = swirBand
                }
                if sourceNoData[bandA] == a || sourceNoData[bandB] == b { continue }
                let denominator = a + b
                guard abs(denominator) > 0.000001 else { continue }
                var value = (a - b) / denominator
                if index == .savi {
                    let soilFactor = Float(soilAdjustment)
                    let saviDenominator = denominator + soilFactor
                    guard abs(saviDenominator) > 0.000001 else { continue }
                    value = (a - b) / saviDenominator * (1.0 + soilFactor)
                }
                if value.isFinite { result[pixel] = value }
            }

            let writeStatus = result.withUnsafeMutableBufferPointer { ptr in
                GDALRasterIO(
                    outputBand, GF_Write,
                    0, Int32(row), Int32(width), Int32(rows),
                    ptr.baseAddress, Int32(width), Int32(rows),
                    GDT_Float32, 0, 0
                )
            }
            guard writeStatus == CE_None else { throw RasterAnalysisError.writeFailed }
            row += rows
        }

        GDALFlushCache(output)
    }

    static func terrain(
        sourceURL: URL,
        outputURL: URL,
        operation: RasterTerrainOperation,
        scale: Double = 1
    ) throws {
        guard let source = GDALOpen(sourceURL.path, GA_ReadOnly) else {
            throw RasterAnalysisError.cannotOpen
        }
        defer { GDALClose(source) }

        var arguments: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>? = nil
        for item in ["-of", "GTiff", "-compute_edges"] {
            arguments = CSLAddString(arguments, item)
        }
        if operation == .hillshade {
            for item in ["-az", "315", "-alt", "45", "-z", String(scale)] {
                arguments = CSLAddString(arguments, item)
            }
        } else if operation == .slope {
            for item in ["-s", String(scale)] {
                arguments = CSLAddString(arguments, item)
            }
        }
        defer { CSLDestroy(arguments) }

        guard let options = GDALDEMProcessingOptionsNew(arguments, nil) else {
            throw RasterAnalysisError.createFailed
        }
        defer { GDALDEMProcessingOptionsFree(options) }
        try? FileManager.default.removeItem(at: outputURL)
        var usageError: Int32 = 0
        let outputPath = outputURL.path
        let result = outputPath.withCString { destination in
            operation.rawValue.lowercased().withCString { processing in
                GDALDEMProcessing(destination, nil, source, processing, options, &usageError)
            }
        }
        guard let result else { throw RasterAnalysisError.writeFailed }
        GDALClose(result)
    }
}
