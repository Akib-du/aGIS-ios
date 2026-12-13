import SwiftUI
import MapKit

enum XYZBasemapProvider: String, CaseIterable, Identifiable {
    case openStreetMap = "OpenStreetMap"
    case esriWorldImagery = "Esri World Imagery"

    var id: String { rawValue }

    var urlTemplate: String {
        switch self {
        case .openStreetMap:
            return "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
        case .esriWorldImagery:
            return "https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}"
        }
    }

    var attribution: String {
        switch self {
        case .openStreetMap:
            return "© OpenStreetMap contributors"
        case .esriWorldImagery:
            return "Tiles © Esri and its contributors"
        }
    }

    var maximumZoom: Int {
        switch self {
        case .openStreetMap: return 19
        case .esriWorldImagery: return 19
        }
    }
}

struct XYZBasemapView: View {
    let provider: XYZBasemapProvider
    let initialCoordinate: CLLocationCoordinate2D
    let initialZoom: Double

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomLeading) {
                XYZBasemapMapView(
                    provider: provider,
                    initialCoordinate: initialCoordinate,
                    initialZoom: initialZoom
                )
                .ignoresSafeArea(edges: .bottom)

                Text(provider.attribution)
                    .font(.caption2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(12)
            }
            .navigationTitle(provider.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct XYZBasemapMapView: UIViewRepresentable {
    let provider: XYZBasemapProvider
    let initialCoordinate: CLLocationCoordinate2D
    let initialZoom: Double

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.isRotateEnabled = true
        mapView.isPitchEnabled = true
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.showsUserLocation = true

        let overlay = MKTileOverlay(urlTemplate: provider.urlTemplate)
        overlay.canReplaceMapContent = true
        overlay.tileSize = CGSize(width: 256, height: 256)
        overlay.minimumZ = 0
        overlay.maximumZ = CGFloat(provider.maximumZoom)
        context.coordinator.tileOverlay = overlay
        mapView.addOverlay(overlay, level: .aboveLabels)

        let zoom = max(1, min(Double(provider.maximumZoom), initialZoom))
        let span = max(0.0005, 180 / pow(2, zoom))
        let region = MKCoordinateRegion(
            center: initialCoordinate,
            span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
        )
        mapView.setRegion(region, animated: false)
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        guard context.coordinator.tileOverlay?.urlTemplate != provider.urlTemplate else { return }
        if let oldOverlay = context.coordinator.tileOverlay {
            mapView.removeOverlay(oldOverlay)
        }
        let overlay = MKTileOverlay(urlTemplate: provider.urlTemplate)
        overlay.canReplaceMapContent = true
        overlay.tileSize = CGSize(width: 256, height: 256)
        overlay.minimumZ = 0
        overlay.maximumZ = CGFloat(provider.maximumZoom)
        context.coordinator.tileOverlay = overlay
        mapView.addOverlay(overlay, level: .aboveLabels)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var tileOverlay: MKTileOverlay?

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tileOverlay = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tileOverlay)
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}
