import SwiftUI
import GDALKit

struct RasterAnalysisToolView: View {
    @Binding var layers: [MapLayer]
    @Binding var activeLayerID: UUID?
    @Environment(\.dismiss) private var dismiss

    @State private var sourceLayerID: UUID?
    @State private var mode = "Spectral index"
    @State private var index: RasterSpectralIndex = .ndvi
    @State private var terrainOperation: RasterTerrainOperation = .slope
    @State private var curvatureType: RasterCurvatureType = .profile
    @State private var curvatureBand = "1"
    @State private var mathOperation: RasterMathOperation = .add
    @State private var mathBandA = "1"
    @State private var mathBandB = "2"
    @State private var redBand = "4"
    @State private var greenBand = "3"
    @State private var nirBand = "8"
    @State private var swirBand = "11"
    @State private var hydrologyFlowLayerID: UUID?
    @State private var hydrologySlopeBand = "1"
    @State private var hydrologyFlowBand = "1"
    @State private var hydrologyCellSize = "30"
    @State private var hydrologyIndex: HydrologyRasterIndex = .twi
    @State private var reclassBand = "1"
    @State private var reclassClasses = "5"
    @State private var targetEPSG = "32646"
    @State private var targetResolution = ""
    @State private var resampling: RasterResamplingAlgorithm = .bilinear
    @State private var soilAdjustment = "0.5"
    @State private var thermalBand = "1"
    @State private var thermalProduct: LandsatThermalProduct = .level2SurfaceTemperature
    @State private var radianceScale = ""
    @State private var radianceOffset = ""
    @State private var thermalK1 = "774.8853"
    @State private var thermalK2 = "1321.0789"
    @State private var thermalWavelength = "10.9"
    @State private var thermalEmissivity = "0.97"
    @State private var l2TemperatureScale = "0.00341802"
    @State private var l2TemperatureOffset = "149.0"
    @State private var thermalMetric: ThermalMetric = .uhiAnomaly
    @State private var ruralReferenceMean = ""
    @State private var metricBand = "1"
    @State private var isProcessing = false
    @State private var errorMessage: String?

    private var rasterLayers: [MapLayer] {
        layers.filter { $0.kind == .raster && $0.sourceURL != nil }
    }

    init(layers: Binding<[MapLayer]>, activeLayerID: Binding<UUID?>) {
        self._layers = layers
        self._activeLayerID = activeLayerID
        _sourceLayerID = State(initialValue: layers.wrappedValue.first(where: {
            $0.kind == .raster && $0.sourceURL != nil
        })?.id)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Input raster") {
                    if rasterLayers.isEmpty {
                        ContentUnavailableView(
                            "No raster layer",
                            systemImage: "square.3.layers.3d",
                            description: Text("Add a GeoTIFF raster first.")
                        )
                    } else {
                        Picker("Raster", selection: $sourceLayerID) {
                            ForEach(rasterLayers) { layer in
                                Text(layer.name).tag(Optional(layer.id))
                            }
                        }
                        Text("Source: \(selectedSource?.sourceURL?.lastPathComponent ?? "—")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Analysis") {
                    Picker("Tool type", selection: $mode) {
                        Text("Spectral index").tag("Spectral index")
                        Text("Raster calculator").tag("Raster calculator")
                        Text("Terrain").tag("Terrain")
                        Text("Curvature").tag("Curvature")
                        Text("Reclassify").tag("Reclassify")
                        Text("Reproject / resample").tag("Reproject / resample")
                        Text("Hydrology (TWI / SPI)").tag("Hydrology")
                        Text("Thermal LST").tag("Thermal LST")
                        Text("UHI / UTFVI").tag("Thermal metric")
                    }
                    if mode == "Spectral index" {
                        Picker("Index", selection: $index) {
                            ForEach(RasterSpectralIndex.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        Text(index.formula)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        bandField("Red band", value: $redBand)
                        bandField("Green band", value: $greenBand)
                        bandField("NIR band", value: $nirBand)
                        bandField("SWIR band", value: $swirBand)
                        if index == .savi {
                            bandField("Soil adjustment L (0–1)", value: $soilAdjustment)
                        }
                    } else if mode == "Raster calculator" {
                        Picker("Operation", selection: $mathOperation) {
                            ForEach(RasterMathOperation.allCases) { item in
                                Text("\(item.rawValue) (\(item.symbol))").tag(item)
                            }
                        }
                        bandField("Band A", value: $mathBandA)
                        bandField("Band B", value: $mathBandB)
                        Text("B\(mathBandA) \(mathOperation.symbol) B\(mathBandB). Division by zero and source NoData pixels are written as NoData in the output.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if mode == "Reclassify" {
                        bandField("Input band", value: $reclassBand)
                        bandField("Number of classes (2–32)", value: $reclassClasses)
                        Text("Divides the valid band value range into equal intervals. Output classes are stored as integer values 1…N; NoData pixels remain NoData (-1).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if mode == "Thermal LST" {
                        Picker("Landsat product", selection: $thermalProduct) {
                            ForEach(LandsatThermalProduct.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        bandField("Thermal band", value: $thermalBand)
                        if thermalProduct == .level1Radiance {
                            bandField("Radiance multiplier", value: $radianceScale)
                            bandField("Radiance add", value: $radianceOffset)
                            bandField("K1 constant", value: $thermalK1)
                            bandField("K2 constant", value: $thermalK2)
                            bandField("Wavelength (µm)", value: $thermalWavelength)
                            bandField("Emissivity (0–1)", value: $thermalEmissivity)
                            Text("Enter the values from the Landsat MTL metadata for the selected thermal band. Output is emissivity-corrected land-surface temperature in °C.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            bandField("Temperature scale", value: $l2TemperatureScale)
                            bandField("Temperature offset (K)", value: $l2TemperatureOffset)
                            Text("For Landsat Collection 2 Level-2 ST products, confirm scale/offset from the product metadata. Default values are the common ST_B10 scaling constants; output is °C.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if mode == "Thermal metric" {
                        Picker("Metric", selection: $thermalMetric) {
                            ForEach(ThermalMetric.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        bandField("LST band (°C)", value: $metricBand)
                        if thermalMetric == .uhiAnomaly {
                            bandField("Rural reference LST (°C)", value: $ruralReferenceMean)
                            Text("Produces pixel LST minus the user-supplied rural reference temperature. This is a local UHI anomaly raster; choose a defensible rural reference area/mean first.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("UTFVI = (LST(K) − mean LST(K)) / mean LST(K), with the mean calculated from valid cells in the input raster.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if mode == "Hydrology" {
                        Picker("Index", selection: $hydrologyIndex) {
                            ForEach(HydrologyRasterIndex.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        Picker("Slope raster (degrees)", selection: $sourceLayerID) {
                            ForEach(rasterLayers) { layer in
                                Text(layer.name).tag(Optional(layer.id))
                            }
                        }
                        Picker("Flow accumulation raster", selection: $hydrologyFlowLayerID) {
                            ForEach(rasterLayers.filter { $0.id != sourceLayerID }) { layer in
                                Text(layer.name).tag(Optional(layer.id))
                            }
                        }
                        bandField("Slope band", value: $hydrologySlopeBand)
                        bandField("Flow accumulation band", value: $hydrologyFlowBand)
                        bandField("Cell size (metres)", value: $hydrologyCellSize)
                        Text("Inputs must be aligned to the same grid and CRS. Slope values must be degrees; flow accumulation should be upstream cell counts. Specific catchment area = flow accumulation × cell size.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if mode == "Curvature" {
                        Picker("Curvature type", selection: $curvatureType) {
                            ForEach(RasterCurvatureType.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        bandField("Elevation band", value: $curvatureBand)
                        Text("Computes profile or plan curvature from a 3×3 DEM neighbourhood. The DEM must be north-up and in a projected CRS with metre units; edge cells and NoData neighbourhoods are written as NoData.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if mode == "Reproject / resample" {
                        bandField("Target EPSG", value: $targetEPSG)
                        HStack {
                            Text("Pixel size (optional)")
                            Spacer()
                            TextField("Metres/units", text: $targetResolution)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 120)
                        }
                        Picker("Resampling", selection: $resampling) {
                            ForEach(RasterResamplingAlgorithm.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        Text("Uses GDAL Warp and PROJ. Leave pixel size empty to keep GDAL's calculated output resolution.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Terrain operation", selection: $terrainOperation) {
                            ForEach(RasterTerrainOperation.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        Text("Uses GDAL DEMProcessing. Input should be a georeferenced elevation raster in a suitable projected CRS.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button {
                        run()
                    } label: {
                        HStack {
                            Spacer()
                            if isProcessing {
                                ProgressView("Processing raster…")
                            } else {
                                Label("Run raster analysis", systemImage: "play.fill")
                            }
                            Spacer()
                        }
                    }
                    .disabled(isProcessing || selectedSource?.sourceURL == nil || !validParameters)
                }
            }
            .navigationTitle("Raster Analysis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
            .alert("Raster analysis", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func bandField(_ title: String, value: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("Band", text: value)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
        }
    }

    private var selectedSource: MapLayer? {
        rasterLayers.first(where: { $0.id == sourceLayerID })
    }

    private var validParameters: Bool {
        if mode == "Curvature" { return (Int(curvatureBand) ?? 0) > 0 }
        if mode == "Terrain" { return true }
        if mode == "Reclassify" {
            let band = Int(reclassBand) ?? 0
            let classes = Int(reclassClasses) ?? 0
            return band > 0 && (2...32).contains(classes)
        }
        if mode == "Thermal LST" {
            let band = Int(thermalBand) ?? 0
            guard band > 0 else { return false }
            if thermalProduct == .level1Radiance {
                guard let mult = Double(radianceScale), mult.isFinite, mult > 0,
                      let add = Double(radianceOffset), add.isFinite,
                      let k1 = Double(thermalK1), k1.isFinite, k1 > 0,
                      let k2 = Double(thermalK2), k2.isFinite, k2 > 0,
                      let wavelength = Double(thermalWavelength), wavelength.isFinite, wavelength > 0,
                      let emissivity = Double(thermalEmissivity), emissivity.isFinite,
                      emissivity > 0, emissivity <= 1 else { return false }
                return true
            }
            guard let scale = Double(l2TemperatureScale), scale.isFinite, scale > 0,
                  let offset = Double(l2TemperatureOffset), offset.isFinite, offset > 0 else { return false }
            return true
        }
        if mode == "Thermal metric" {
            guard (Int(metricBand) ?? 0) > 0 else { return false }
            if thermalMetric == .uhiAnomaly {
                return Double(ruralReferenceMean).map { $0.isFinite && (-100...100).contains($0) } ?? false
            }
            return true
        }
        if mode == "Hydrology" {
            return hydrologyFlowLayerID != nil
                && hydrologyFlowLayerID != sourceLayerID
                && (Int(hydrologySlopeBand) ?? 0) > 0
                && (Int(hydrologyFlowBand) ?? 0) > 0
                && (Double(hydrologyCellSize).map { $0.isFinite && $0 > 0 } ?? false)
        }
        if mode == "Reproject / resample" {
            let epsg = Int(targetEPSG) ?? 0
            let resolution = targetResolution.trimmingCharacters(in: .whitespacesAndNewlines)
            return (1000...999999).contains(epsg)
                && (resolution.isEmpty || (Double(resolution).map { $0.isFinite && $0 > 0 } ?? false))
        }
        if mode == "Raster calculator" {
            return (Int(mathBandA) ?? 0) > 0 && (Int(mathBandB) ?? 0) > 0
        }
        let bandValues = [Int(redBand), Int(greenBand), Int(nirBand), Int(swirBand)]
        guard bandValues.allSatisfy({ ($0 ?? 0) > 0 }) else { return false }
        return index != .savi || (Double(soilAdjustment).map { $0 >= 0 && $0 <= 1 } ?? false)
    }

    private func run() {
        guard let source = selectedSource, let sourceURL = source.sourceURL else { return }
        let fileManager = FileManager.default
        let outputFolder = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Analysis", isDirectory: true)
        do {
            try fileManager.createDirectory(at: outputFolder, withIntermediateDirectories: true)
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        let operationName: String
        if mode == "Curvature" {
            operationName = curvatureType.rawValue.replacingOccurrences(of: " ", with: "_")
        } else if mode == "Terrain" {
            operationName = terrainOperation.rawValue
        } else if mode == "Reclassify" {
            operationName = "Reclass_B\(reclassBand)_C\(reclassClasses)"
        } else if mode == "Hydrology" {
            operationName = hydrologyIndex == .twi ? "TWI" : "SPI"
        } else if mode == "Thermal LST" {
            operationName = thermalProduct == .level1Radiance ? "LST_L1" : "LST_L2"
        } else if mode == "Thermal metric" {
            operationName = thermalMetric == .uhiAnomaly ? "UHI_Anomaly" : "UTFVI"
        } else if mode == "Reproject / resample" {
            operationName = "EPSG\(targetEPSG)_\(resampling.gdalName)"
        } else if mode == "Raster calculator" {
            operationName = "BandMath_\(mathOperation.rawValue)_B\(mathBandA)_B\(mathBandB)"
        } else {
            operationName = index.rawValue
        }
        let outputURL = outputFolder.appendingPathComponent(
            "\(source.name.replacingOccurrences(of: " ", with: "_"))_\(operationName).tif"
        )
        let cacheURL = outputFolder.appendingPathComponent(
            "\(UUID().uuidString)_3857.tif"
        )
        let selectedIndex = index
        let selectedTerrain = terrainOperation
        let selectedCurvature = curvatureType
        let selectedCurvatureBand = Int(curvatureBand) ?? 1
        let selectedMathOperation = mathOperation
        let mathBands = (Int(mathBandA) ?? 1, Int(mathBandB) ?? 1)
        let selectedReclassBand = Int(reclassBand) ?? 1
        let selectedClassCount = Int(reclassClasses) ?? 5
        let selectedTargetEPSG = Int(targetEPSG) ?? 32646
        let selectedHydrologyIndex = hydrologyIndex
        let selectedSlopeBand = Int(hydrologySlopeBand) ?? 1
        let selectedFlowBand = Int(hydrologyFlowBand) ?? 1
        let selectedCellSize = Double(hydrologyCellSize) ?? 30
        let selectedThermalBand = Int(thermalBand) ?? 1
        let selectedThermalProduct = thermalProduct
        let selectedRadianceScale = Double(radianceScale) ?? 0
        let selectedRadianceOffset = Double(radianceOffset) ?? 0
        let selectedK1 = Double(thermalK1) ?? 0
        let selectedK2 = Double(thermalK2) ?? 0
        let selectedWavelength = Double(thermalWavelength) ?? 0
        let selectedEmissivity = Double(thermalEmissivity) ?? 0
        let selectedL2Scale = Double(l2TemperatureScale) ?? 0
        let selectedL2Offset = Double(l2TemperatureOffset) ?? 0
        let selectedThermalMetric = thermalMetric
        let selectedMetricBand = Int(metricBand) ?? 1
        let selectedRuralMean = Double(ruralReferenceMean)
        let flowAccumulationURL = rasterLayers.first(where: { $0.id == hydrologyFlowLayerID })?.sourceURL
        let resolutionText = targetResolution.trimmingCharacters(in: .whitespacesAndNewlines)
        let selectedResolution = resolutionText.isEmpty ? nil : Double(resolutionText)
        let selectedResampling = resampling
        let bands = (
            Int(redBand) ?? 1,
            Int(greenBand) ?? 1,
            Int(nirBand) ?? 1,
            Int(swirBand) ?? 1
        )
        let soil = Double(soilAdjustment) ?? 0.5
        let selectedMode = mode
        isProcessing = true

        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    if selectedMode == "Curvature" {
                        try RasterCurvatureService.calculate(
                            sourceURL: sourceURL,
                            outputURL: outputURL,
                            bandNumber: selectedCurvatureBand,
                            type: selectedCurvature
                        )
                    } else if selectedMode == "Terrain" {
                        try RasterAnalysisService.terrain(
                            sourceURL: sourceURL,
                            outputURL: outputURL,
                            operation: selectedTerrain
                        )
                    } else if selectedMode == "Reclassify" {
                        try RasterAnalysisService.reclassify(
                            sourceURL: sourceURL,
                            outputURL: outputURL,
                            bandNumber: selectedReclassBand,
                            classCount: selectedClassCount
                        )
                    } else if selectedMode == "Hydrology" {
                        guard let flowAccumulationURL else {
                            throw RasterHydrologyError.cannotOpenInput
                        }
                        try RasterHydrologyService.calculate(
                            slopeURL: sourceURL,
                            flowAccumulationURL: flowAccumulationURL,
                            outputURL: outputURL,
                            slopeBandNumber: selectedSlopeBand,
                            accumulationBandNumber: selectedFlowBand,
                            cellSizeMeters: selectedCellSize,
                            index: selectedHydrologyIndex
                        )
                    } else if selectedMode == "Thermal LST" {
                        try ThermalRasterService.calculateLST(
                            sourceURL: sourceURL,
                            outputURL: outputURL,
                            bandNumber: selectedThermalBand,
                            product: selectedThermalProduct,
                            radianceScale: selectedRadianceScale,
                            radianceOffset: selectedRadianceOffset,
                            k1: selectedK1,
                            k2: selectedK2,
                            wavelengthMicrometers: selectedWavelength,
                            emissivity: selectedEmissivity,
                            surfaceTemperatureScale: selectedL2Scale,
                            surfaceTemperatureOffset: selectedL2Offset
                        )
                    } else if selectedMode == "Thermal metric" {
                        try ThermalRasterService.calculateMetric(
                            sourceURL: sourceURL,
                            outputURL: outputURL,
                            bandNumber: selectedMetricBand,
                            metric: selectedThermalMetric,
                            ruralReferenceMeanCelsius: selectedRuralMean
                        )
                    } else if selectedMode == "Reproject / resample" {
                        try RasterAnalysisService.reproject(
                            sourceURL: sourceURL,
                            outputURL: outputURL,
                            targetEPSG: selectedTargetEPSG,
                            pixelSize: selectedResolution,
                            resampling: selectedResampling
                        )
                    } else if selectedMode == "Raster calculator" {
                        try RasterAnalysisService.calculateMath(
                            sourceURL: sourceURL,
                            outputURL: outputURL,
                            bandA: mathBands.0,
                            bandB: mathBands.1,
                            operation: selectedMathOperation
                        )
                    } else {
                        try RasterAnalysisService.calculateIndex(
                            sourceURL: sourceURL,
                            outputURL: outputURL,
                            index: selectedIndex,
                            redBand: bands.0,
                            greenBand: bands.1,
                            nirBand: bands.2,
                            swirBand: bands.3,
                            soilAdjustment: soil
                        )
                    }
                }.value

                guard let raster = await GDALRaster.load(from: outputURL, cacheTo: cacheURL) else {
                    throw RasterAnalysisError.cannotOpen
                }
                let layer = MapLayer(
                    name: "\(source.name)_\(operationName)",
                    kind: .raster,
                    color: .green,
                    sourceURL: outputURL,
                    crs: "EPSG:3857",
                    raster: raster,
                    rasterCacheURL: cacheURL
                )
                layers.insert(layer, at: 0)
                activeLayerID = layer.id
                isProcessing = false
                dismiss()
            } catch {
                isProcessing = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
