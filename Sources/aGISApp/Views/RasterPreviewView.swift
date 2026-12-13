import SwiftUI
import GDALKit

struct RasterPreviewView: View {
    let layerName: String
    let raster: GDALRaster

    @Environment(\.dismiss) private var dismiss
    @State private var previewImage: CGImage?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Group {
                    if let previewImage {
                        Image(decorative: previewImage, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if isLoading {
                        ProgressView("Rendering raster preview…")
                    } else {
                        ContentUnavailableView(
                            "Preview unavailable",
                            systemImage: "photo",
                            description: Text(errorMessage ?? "The raster could not be rendered.")
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                let bounds = raster.bounds
                VStack(alignment: .leading, spacing: 4) {
                    Text(layerName)
                        .font(.headline)
                    Text("GDAL raster preview • EPSG:3857 display cache")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(String(
                        format: "X: %.1f … %.1f m  |  Y: %.1f … %.1f m",
                        bounds.minX, bounds.maxX, bounds.minY, bounds.maxY
                    ))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding()
            .navigationTitle("Raster preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await renderPreview()
            }
        }
    }

    @MainActor
    private func renderPreview() async {
        let bounds = raster.bounds
        let rasterReference = RasterPreviewReference(raster: raster)
        let result = await Task.detached(priority: .userInitiated) {
            rasterReference.raster.readImage(
                minX: bounds.minX,
                maxX: bounds.maxX,
                minY: bounds.minY,
                maxY: bounds.maxY,
                outW: 1400,
                outH: 1400
            )?.image
        }.value
        previewImage = result
        isLoading = false
        if result == nil {
            errorMessage = "GDAL could not render a display tile for this dataset."
        }
    }
}

private struct RasterPreviewReference: @unchecked Sendable {
    let raster: GDALRaster
}
