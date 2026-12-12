import Foundation
import SwiftUI

struct MapLayer: Identifiable, Hashable {
    let id: UUID
    var name: String
    var kind: LayerKind
    var isVisible: Bool
    var color: Color

    init(
        id: UUID = UUID(),
        name: String,
        kind: LayerKind,
        isVisible: Bool = true,
        color: Color
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isVisible = isVisible
        self.color = color
    }

    static func == (lhs: MapLayer, rhs: MapLayer) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

enum LayerKind: String, CaseIterable {
    case raster = "Raster"
    case vector = "Vector"
    case basemap = "Basemap"

    var symbol: String {
        switch self {
        case .raster: return "square.3.layers.3d"
        case .vector: return "point.3.connected.trianglepath.dotted"
        case .basemap: return "map"
        }
    }
}
