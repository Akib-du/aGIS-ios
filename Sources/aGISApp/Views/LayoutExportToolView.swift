import SwiftUI
import UIKit

struct LayoutExportToolView: View {
    let layers: [MapLayer]
    @Environment(\.dismiss) private var dismiss

    @State private var title = "aGIS Map Layout"
    @State private var pdfData = Data()
    @State private var pngData = Data()
    @State private var showPDFExporter = false
    @State private var showPNGExporter = false
    @State private var previewPNG: Data?
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Page") {
                    TextField("Map title", text: $title)
                    Text("Landscape page • map frame • legend • north arrow • scale bar")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Visible layers") {
                    let visible = layers.filter { $0.isVisible }
                    LabeledContent("Visible layers", value: String(visible.count))
                    LabeledContent("Vector features", value: String(visible.reduce(0) { $0 + $1.features.count }))
                }
                Section("Export") {
                    Button {
                        createPreview()
                    } label: {
                        Label("Generate preview", systemImage: "eye")
                    }
                    Button {
                        exportPDF()
                    } label: {
                        Label("Export PDF", systemImage: "doc.richtext")
                    }
                    Button {
                        exportPNG()
                    } label: {
                        Label("Export PNG", systemImage: "photo")
                    }
                }
                if let previewPNG, let image = UIImage(data: previewPNG) {
                    Section("Preview") {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .navigationTitle("Layout / Print")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .fileExporter(
                isPresented: $showPDFExporter,
                document: LayoutExportDocument(data: pdfData),
                contentType: .pdf,
                defaultFilename: "aGIS_Layout.pdf",
                onCompletion: handleExport
            )
            .fileExporter(
                isPresented: $showPNGExporter,
                document: LayoutExportDocument(data: pngData),
                contentType: .png,
                defaultFilename: "aGIS_Layout.png",
                onCompletion: handleExport
            )
            .alert("Layout export", isPresented: Binding(
                get: { statusMessage != nil },
                set: { if !$0 { statusMessage = nil } }
            )) {
                Button("OK", role: .cancel) { statusMessage = nil }
            } message: {
                Text(statusMessage ?? "")
            }
        }
    }

    private func createPreview() {
        guard let data = LayoutExportService.makePNG(layers: layers, title: title) else {
            statusMessage = "Could not render the layout preview."
            return
        }
        previewPNG = data
    }

    private func exportPDF() {
        pdfData = LayoutExportService.makePDF(layers: layers, title: title)
        showPDFExporter = true
    }

    private func exportPNG() {
        guard let data = LayoutExportService.makePNG(layers: layers, title: title) else {
            statusMessage = "Could not render the PNG layout."
            return
        }
        pngData = data
        showPNGExporter = true
    }

    private func handleExport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url): statusMessage = "Layout saved: \(url.lastPathComponent)"
        case .failure(let error): statusMessage = error.localizedDescription
        }
    }
}
