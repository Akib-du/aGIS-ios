import SwiftUI
import UIKit

private struct CRSChoice: Identifiable {
    let code: String
    let name: String
    var id: String { code }
}

struct CoordinateTransformToolView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var latitudeText: String
    @State private var longitudeText: String
    @State private var targetEPSG = "32646"
    @State private var result: CoordinateTransformResult?
    @State private var errorMessage: String?

    private let commonCRS: [CRSChoice] = [
        CRSChoice(code: "4326", name: "WGS 84 geographic"),
        CRSChoice(code: "3857", name: "WGS 84 / Web Mercator"),
        CRSChoice(code: "32645", name: "WGS 84 / UTM 45N"),
        CRSChoice(code: "32646", name: "WGS 84 / UTM 46N"),
        CRSChoice(code: "32647", name: "WGS 84 / UTM 47N"),
        CRSChoice(code: "32648", name: "WGS 84 / UTM 48N"),
        CRSChoice(code: "32745", name: "WGS 84 / UTM 45S"),
        CRSChoice(code: "32746", name: "WGS 84 / UTM 46S"),
        CRSChoice(code: "32747", name: "WGS 84 / UTM 47S"),
        CRSChoice(code: "32748", name: "WGS 84 / UTM 48S")
    ]

    init(latitude: Double, longitude: Double) {
        _latitudeText = State(initialValue: String(format: "%.7f", latitude))
        _longitudeText = State(initialValue: String(format: "%.7f", longitude))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Input coordinate • EPSG:4326") {
                    HStack {
                        Text("Latitude")
                        Spacer()
                        TextField("Latitude", text: $latitudeText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 150)
                    }
                    HStack {
                        Text("Longitude")
                        Spacer()
                        TextField("Longitude", text: $longitudeText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 150)
                    }
                }

                Section("Target coordinate system") {
                    Picker("Common CRS", selection: $targetEPSG) {
                        ForEach(commonCRS) { option in
                            Text("EPSG:\(option.code) • \(option.name)").tag(option.code)
                        }
                    }
                    TextField("EPSG code", text: $targetEPSG)
                        .keyboardType(.numberPad)
                }

                Section {
                    Button {
                        convert()
                    } label: {
                        Label("Transform coordinate", systemImage: "arrow.left.arrow.right")
                    }
                    .disabled(!canConvert)
                }

                if let result {
                    Section("Output • EPSG:\(result.targetEPSG)") {
                        LabeledContent("Easting / X", value: result.easting.formatted(.number.precision(.fractionLength(3))))
                        LabeledContent("Northing / Y", value: result.northing.formatted(.number.precision(.fractionLength(3))))
                        LabeledContent("Target CRS", value: result.targetCRSName)
                        Button {
                            UIPasteboard.general.string = String(format: "%.3f, %.3f", result.easting, result.northing)
                        } label: {
                            Label("Copy X, Y", systemImage: "doc.on.doc")
                        }
                    }
                }

                Section {
                    Text("Coordinates are transformed by the GISTools/PROJ projection registry. The source map/layer is not modified.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Coordinate transform")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
            .alert("Coordinate transform", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .onChange(of: latitudeText) { _, _ in result = nil }
            .onChange(of: longitudeText) { _, _ in result = nil }
            .onChange(of: targetEPSG) { _, _ in result = nil }
        }
    }

    private var canConvert: Bool {
        guard let latitude = Double(latitudeText),
              let longitude = Double(longitudeText),
              let epsg = Int(targetEPSG) else { return false }
        return latitude.isFinite && longitude.isFinite
            && (-90.0...90.0).contains(latitude)
            && (-180.0...180.0).contains(longitude)
            && epsg > 0
    }

    private func convert() {
        guard let latitude = Double(latitudeText),
              let longitude = Double(longitudeText),
              let epsg = Int(targetEPSG) else { return }
        do {
            result = try CoordinateTransformService.convert(
                latitude: latitude,
                longitude: longitude,
                targetEPSG: epsg
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
