import Foundation
import CGDAL

enum LandsatThermalProduct: String, CaseIterable, Identifiable {
    case level1Radiance = "Level-1 radiance calibration"
    case level2SurfaceTemperature = "Level-2 surface-temperature product"
    var id: String { rawValue }
}

enum ThermalMetric: String, CaseIterable, Identifiable {
    case uhiAnomaly = "UHI anomaly"
    case utfvi = "UTFVI"
    var id: String { rawValue }
}

enum ThermalRasterError: LocalizedError {
    case cannotOpen
    case invalidBand
    case invalidCalibration
    case invalidReferenceMean
    case readFailed
    case createFailed
    case writeFailed
    case noValidCells

    var errorDescription: String? {
        switch self {
        case .cannotOpen: return "GDAL could not open the selected thermal raster."
        case .invalidBand: return "The selected thermal band does not exist."
        case .invalidCalibration: return "Check the radiance or temperature scale, offset, K1, K2, wavelength and emissivity parameters."
        case .invalidReferenceMean: return "Enter a finite rural reference LST in degrees Celsius."
        case .readFailed: return "GDAL could not read a thermal raster block."
        case .createFailed: return "GDAL could not create the thermal output GeoTIFF."
        case .writeFailed: return "GDAL could not write the thermal output block."
        case .noValidCells: return "The selected raster has no valid thermal cells after NoData filtering."
        }
    }
}

enum ThermalRasterService {
    /// Produces LST in degrees Celsius from Landsat thermal DN values.
    /// Level-1 uses radiance calibration, Planck constants and emissivity correction.
    /// Level-2 uses the published product scale and offset and assumes the product
    /// is already surface-temperature corrected.
    static func calculateLST(
        sourceURL: URL,
        outputURL: URL,
        bandNumber: Int,
        product: LandsatThermalProduct,
        radianceScale: Double,
        radianceOffset: Double,
        k1: Double,
        k2: Double,
        wavelengthMicrometers: Double,
        emissivity: Double,
        surfaceTemperatureScale: Double,
        surfaceTemperatureOffset: Double
    ) throws {
        switch product {
        case .level1Radiance:
            guard radianceScale.isFinite, radianceOffset.isFinite,
                  k1.isFinite, k1 > 0, k2.isFinite, k2 > 0,
                  wavelengthMicrometers.isFinite, wavelengthMicrometers > 0,
                  emissivity.isFinite, emissivity > 0, emissivity <= 1 else {
                throw ThermalRasterError.invalidCalibration
            }
        case .level2SurfaceTemperature:
            guard surfaceTemperatureScale.isFinite, surfaceTemperatureScale > 0,
                  surfaceTemperatureOffset.isFinite, surfaceTemperatureOffset > 0 else {
                throw ThermalRasterError.invalidCalibration
            }
        }

        guard let source = GDALOpen(sourceURL.path, GA_ReadOnly) else {
            throw ThermalRasterError.cannotOpen
        }
        defer { GDALClose(source) }

        let width = Int(GDALGetRasterXSize(source))
        let height = Int(GDALGetRasterYSize(source))
        guard width > 0, height > 0,
              bandNumber >= 1,
              bandNumber <= Int(GDALGetRasterCount(source)),
              let inputBand = GDALGetRasterBand(source, Int32(bandNumber)) else {
            throw ThermalRasterError.invalidBand
        }

        var hasNoData: Int32 = 0
        let noData = Float(GDALGetRasterNoDataValue(inputBand, &hasNoData))
        var geotransform = [Double](repeating: 0, count: 6)
        let hasTransform = GDALGetGeoTransform(source, &geotransform) == CE_None
        let projection = GDALGetProjectionRef(source)
        guard let driver = "GTiff".withCString({ GDALGetDriverByName($0) }) else {
            throw ThermalRasterError.createFailed
        }

        try? FileManager.default.removeItem(at: outputURL)
        let output = outputURL.path.withCString {
            GDALCreate(driver, $0, Int32(width), Int32(height), 1, GDT_Float32, nil)
        }
        guard let output else { throw ThermalRasterError.createFailed }
        defer { GDALClose(output) }

        if hasTransform { GDALSetGeoTransform(output, &geotransform) }
        if let projection { GDALSetProjection(output, projection) }
        guard let outputBand = GDALGetRasterBand(output, 1) else {
            throw ThermalRasterError.createFailed
        }
        let outputNoData: Float = -9999
        GDALSetRasterNoDataValue(outputBand, Double(outputNoData))
        let description = "Land Surface Temperature (°C)"
        description.withCString { GDALSetDescription(outputBand, $0) }

        let rowBlock = 256
        var row = 0
        var validCells = 0
        while row < height {
            let rows = min(rowBlock, height - row)
            let count = width * rows
            var input = [Float](repeating: 0, count: count)
            let readStatus = input.withUnsafeMutableBufferPointer { pointer in
                GDALRasterIO(
                    inputBand, GF_Read,
                    0, Int32(row), Int32(width), Int32(rows),
                    pointer.baseAddress, Int32(width), Int32(rows),
                    GDT_Float32, 0, 0
                )
            }
            guard readStatus == CE_None else { throw ThermalRasterError.readFailed }

            var outputValues = [Float](repeating: outputNoData, count: count)
            for cell in 0..<count {
                let dn = input[cell]
                guard dn.isFinite, hasNoData == 0 || dn != noData else { continue }

                let temperatureCelsius: Double
                switch product {
                case .level1Radiance:
                    let radiance = Double(dn) * radianceScale + radianceOffset
                    guard radiance.isFinite, radiance > 0 else { continue }
                    let brightnessKelvin = k2 / log((k1 / radiance) + 1.0)
                    guard brightnessKelvin.isFinite, brightnessKelvin > 0 else { continue }
                    let emissivityCorrection = 1.0
                        + (wavelengthMicrometers * brightnessKelvin / 14_388.0) * log(emissivity)
                    guard emissivityCorrection.isFinite, emissivityCorrection > 0 else { continue }
                    temperatureCelsius = (brightnessKelvin / emissivityCorrection) - 273.15
                case .level2SurfaceTemperature:
                    temperatureCelsius = ((Double(dn) * surfaceTemperatureScale) + surfaceTemperatureOffset) - 273.15
                }

                guard temperatureCelsius.isFinite,
                      abs(temperatureCelsius) < 200 else { continue }
                outputValues[cell] = Float(temperatureCelsius)
                validCells += 1
            }

            let writeStatus = outputValues.withUnsafeMutableBufferPointer { pointer in
                GDALRasterIO(
                    outputBand, GF_Write,
                    0, Int32(row), Int32(width), Int32(rows),
                    pointer.baseAddress, Int32(width), Int32(rows),
                    GDT_Float32, 0, 0
                )
            }
            guard writeStatus == CE_None else { throw ThermalRasterError.writeFailed }
            row += rows
        }

        guard validCells > 0 else { throw ThermalRasterError.noValidCells }
        GDALFlushCache(output)
    }

    /// Creates a local LST anomaly (UHI proxy) or UTFVI raster from an LST-in-Celsius band.
    /// UTFVI uses absolute temperature in Kelvin for the normalized denominator.
    static func calculateMetric(
        sourceURL: URL,
        outputURL: URL,
        bandNumber: Int,
        metric: ThermalMetric,
        ruralReferenceMeanCelsius: Double?
    ) throws {
        if metric == .uhiAnomaly {
            guard let ruralReferenceMeanCelsius,
                  ruralReferenceMeanCelsius.isFinite,
                  (-100...100).contains(ruralReferenceMeanCelsius) else {
                throw ThermalRasterError.invalidReferenceMean
            }
        }

        guard let source = GDALOpen(sourceURL.path, GA_ReadOnly) else {
            throw ThermalRasterError.cannotOpen
        }
        defer { GDALClose(source) }

        let width = Int(GDALGetRasterXSize(source))
        let height = Int(GDALGetRasterYSize(source))
        guard width > 0, height > 0,
              bandNumber >= 1,
              bandNumber <= Int(GDALGetRasterCount(source)),
              let inputBand = GDALGetRasterBand(source, Int32(bandNumber)) else {
            throw ThermalRasterError.invalidBand
        }

        var hasNoData: Int32 = 0
        let noData = Float(GDALGetRasterNoDataValue(inputBand, &hasNoData))
        var meanKelvin = 0.0
        var validCount = 0
        let rowBlock = 256
        var row = 0

        if metric == .utfvi {
            while row < height {
                let rows = min(rowBlock, height - row)
                let count = width * rows
                var input = [Float](repeating: 0, count: count)
                let status = input.withUnsafeMutableBufferPointer { pointer in
                    GDALRasterIO(
                        inputBand, GF_Read,
                        0, Int32(row), Int32(width), Int32(rows),
                        pointer.baseAddress, Int32(width), Int32(rows),
                        GDT_Float32, 0, 0
                    )
                }
                guard status == CE_None else { throw ThermalRasterError.readFailed }
                for value in input {
                    guard value.isFinite, hasNoData == 0 || value != noData else { continue }
                    let kelvin = Double(value) + 273.15
                    guard kelvin > 0 else { continue }
                    meanKelvin += kelvin
                    validCount += 1
                }
                row += rows
            }
            guard validCount > 0, meanKelvin > 0 else {
                throw ThermalRasterError.noValidCells
            }
            meanKelvin /= Double(validCount)
        }

        var geotransform = [Double](repeating: 0, count: 6)
        let hasTransform = GDALGetGeoTransform(source, &geotransform) == CE_None
        let projection = GDALGetProjectionRef(source)
        guard let driver = "GTiff".withCString({ GDALGetDriverByName($0) }) else {
            throw ThermalRasterError.createFailed
        }
        try? FileManager.default.removeItem(at: outputURL)
        let output = outputURL.path.withCString {
            GDALCreate(driver, $0, Int32(width), Int32(height), 1, GDT_Float32, nil)
        }
        guard let output else { throw ThermalRasterError.createFailed }
        defer { GDALClose(output) }
        if hasTransform { GDALSetGeoTransform(output, &geotransform) }
        if let projection { GDALSetProjection(output, projection) }
        guard let outputBand = GDALGetRasterBand(output, 1) else {
            throw ThermalRasterError.createFailed
        }
        let outputNoData: Float = -9999
        GDALSetRasterNoDataValue(outputBand, Double(outputNoData))
        let description = metric == .uhiAnomaly
            ? "Local LST anomaly relative to user-supplied rural reference (°C)"
            : "UTFVI = (LST(K) - mean LST(K)) / mean LST(K)"
        description.withCString { GDALSetDescription(outputBand, $0) }

        row = 0
        while row < height {
            let rows = min(rowBlock, height - row)
            let count = width * rows
            var input = [Float](repeating: 0, count: count)
            let readStatus = input.withUnsafeMutableBufferPointer { pointer in
                GDALRasterIO(
                    inputBand, GF_Read,
                    0, Int32(row), Int32(width), Int32(rows),
                    pointer.baseAddress, Int32(width), Int32(rows),
                    GDT_Float32, 0, 0
                )
            }
            guard readStatus == CE_None else { throw ThermalRasterError.readFailed }

            var outputValues = [Float](repeating: outputNoData, count: count)
            for cell in 0..<count {
                let celsius = input[cell]
                guard celsius.isFinite, hasNoData == 0 || celsius != noData else { continue }
                let value: Double
                switch metric {
                case .uhiAnomaly:
                    value = Double(celsius) - (ruralReferenceMeanCelsius ?? 0)
                case .utfvi:
                    let kelvin = Double(celsius) + 273.15
                    guard kelvin > 0, meanKelvin > 0 else { continue }
                    value = (kelvin - meanKelvin) / meanKelvin
                }
                guard value.isFinite, abs(value) < 10_000 else { continue }
                outputValues[cell] = Float(value)
            }

            let writeStatus = outputValues.withUnsafeMutableBufferPointer { pointer in
                GDALRasterIO(
                    outputBand, GF_Write,
                    0, Int32(row), Int32(width), Int32(rows),
                    pointer.baseAddress, Int32(width), Int32(rows),
                    GDT_Float32, 0, 0
                )
            }
            guard writeStatus == CE_None else { throw ThermalRasterError.writeFailed }
            row += rows
        }
        GDALFlushCache(output)
    }
}
