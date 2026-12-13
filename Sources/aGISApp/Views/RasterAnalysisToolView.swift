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
                        Text("Reclassify").tag("Reclassify")
                        Text("Reproject / resample").tag("Reproject / resample")
                        Text("Hydrology (TWI / SPI)").tag("Hydrology")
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
        if mode == "Terrain" { return true }
        if mode == "Reclassify" {
            let band = Int(reclassBand) ?? 0
            let classes = Int(reclassClasses) ?? 0
            return band > 0 && (2...32).contains(classes)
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
        if mode == "Terrain" {
            operationName = terrainOperation.rawValue
        } else if mode == "Reclassify" {
            operationName = "Reclass_B\(reclassBand)_C\(reclassClasses)"
        } else if mode == "Hydrology" {
            operationName = hydrologyIndex == .twi ? "TWI" : "SPI"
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
        let selectedMathOperation = mathOperation
        let mathBands = (Int(mathBandA) ?? 1, Int(mathBandB) ?? 1)
        let selectedReclassBand = Int(reclassBand) ?? 1
        let selectedClassCount = Int(reclassClasses) ?? 5
        let selectedTargetEPSG = Int(targetEPSG) ?? 32646
        let selectedHydrologyIndex = hydrologyIndex
        let selectedSlopeBand = Int(hydrologySlopeBand) ?? 1
        let selectedFlowBand = Int(hydrologyFlowBand) ?? 1
        let selectedCellSize = Double(hydrologyCellSize) ?? 30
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
                    if selectedMode == "Terrain" {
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
