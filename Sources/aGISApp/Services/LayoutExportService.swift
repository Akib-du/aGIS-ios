import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit
import CoreLocation

enum LayoutExportService {
    static func makePNG(layers: [MapLayer], title: String) -> Data? {
        let size = CGSize(width: 2400, height: 1700)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            draw(layers: layers, title: title, in: context.cgContext, size: size)
        }.pngData()
    }

    static func makePDF(layers: [MapLayer], title: String) -> Data {
        let page = CGRect(x: 0, y: 0, width: 2400, height: 1700)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        return renderer.pdfData { context in
            context.beginPage()
            if let cg = UIGraphicsGetCurrentContext() {
                draw(layers: layers, title: title, in: cg, size: page.size)
            }
        }
    }

    private static func draw(layers: [MapLayer], title: String, in context: CGContext, size: CGSize) {
        let page = CGRect(origin: .zero, size: size)
        context.setFillColor(UIColor.white.cgColor)
        context.fill(page)

        let mapRect = CGRect(x: 100, y: 220, width: 1550, height: 1280)
        let legendRect = CGRect(x: 1700, y: 240, width: 600, height: 930)
        drawText(title, rect: CGRect(x: 100, y: 65, width: 2000, height: 100),
                 font: .boldSystemFont(ofSize: 62), color: .black)
        drawText("aGIS • Geographic Information System", rect: CGRect(x: 100, y: 155, width: 1800, height: 40),
                 font: .systemFont(ofSize: 25), color: .darkGray)

        context.setStrokeColor(UIColor.darkGray.cgColor)
        context.setLineWidth(3)
        context.stroke(mapRect)
        context.setFillColor(UIColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1).cgColor)
        context.fill(mapRect.insetBy(dx: 2, dy: 2))

        let visible = layers.filter { $0.isVisible && $0.kind == .vector && !$0.features.isEmpty }
        let coordinates = visible.flatMap { layer in
            layer.features.compactMap(\.geometry).flatMap { geometry in
                geometry.pointCoordinates
                    + geometry.lineCoordinateGroups.flatMap { $0 }
                    + geometry.polygonCoordinateGroups.flatMap { $0 }
            }
        }
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        var minLat = latitudes.min() ?? 23.5
        var maxLat = latitudes.max() ?? 24.1
        var minLon = longitudes.min() ?? 90.1
        var maxLon = longitudes.max() ?? 90.7
        let centerLat = (minLat + maxLat) / 2
        let cosLat = max(0.15, cos(centerLat * .pi / 180))
        var lonSpan = max(maxLon - minLon, 0.005)
        var latSpan = max(maxLat - minLat, 0.005)
        let aspect = mapRect.width / mapRect.height
        if lonSpan * cosLat / latSpan > aspect {
            let newLatSpan = lonSpan * cosLat / aspect
            let pad = (newLatSpan - latSpan) / 2
            minLat -= pad; maxLat += pad; latSpan = newLatSpan
        } else {
            let newLonSpan = latSpan * aspect / cosLat
            let pad = (newLonSpan - lonSpan) / 2
            minLon -= pad; maxLon += pad; lonSpan = newLonSpan
        }

        func point(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
            CGPoint(
                x: mapRect.minX + CGFloat((coordinate.longitude - minLon) / lonSpan) * mapRect.width,
                y: mapRect.maxY - CGFloat((coordinate.latitude - minLat) / latSpan) * mapRect.height
            )
        }

        context.saveGState()
        context.clip(to: mapRect.insetBy(dx: 3, dy: 3))
        for layer in visible {
            let color = UIColor(layer.color)
            for feature in layer.features {
                guard let geometry = feature.geometry else { continue }
                for ring in geometry.polygonCoordinateGroups {
                    guard ring.count >= 3 else { continue }
                    let path = CGMutablePath()
                    path.move(to: point(ring[0]))
                    for coordinate in ring.dropFirst() { path.addLine(to: point(coordinate)) }
                    path.closeSubpath()
                    context.setFillColor(color.withAlphaComponent(0.20).cgColor)
                    context.setStrokeColor(color.cgColor)
                    context.setLineWidth(3)
                    context.addPath(path)
                    context.drawPath(using: .fillStroke)
                }
                for line in geometry.lineCoordinateGroups {
                    guard line.count >= 2 else { continue }
                    let path = CGMutablePath()
                    path.move(to: point(line[0]))
                    for coordinate in line.dropFirst() { path.addLine(to: point(coordinate)) }
                    context.setStrokeColor(color.cgColor)
                    context.setLineWidth(4)
                    context.addPath(path)
                    context.strokePath()
                }
                for coordinate in geometry.pointCoordinates {
                    let p = point(coordinate)
                    context.setFillColor(color.cgColor)
                    context.fillEllipse(in: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18))
                    context.setStrokeColor(UIColor.white.cgColor)
                    context.setLineWidth(2)
                    context.strokeEllipse(in: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18))
                }
            }
        }
        context.restoreGState()

        drawText("LEGEND", rect: CGRect(x: legendRect.minX, y: legendRect.minY, width: 500, height: 45),
                 font: .boldSystemFont(ofSize: 30), color: .black)
        var legendY = legendRect.minY + 80
        for layer in visible {
            context.setFillColor(UIColor(layer.color).cgColor)
            context.fill(CGRect(x: legendRect.minX, y: legendY + 4, width: 26, height: 26))
            drawText(layer.name, rect: CGRect(x: legendRect.minX + 45, y: legendY, width: 500, height: 38),
                     font: .systemFont(ofSize: 25), color: .darkText)
            legendY += 54
        }
        if visible.isEmpty {
            drawText("No visible vector layers", rect: CGRect(x: legendRect.minX, y: legendY, width: 500, height: 40),
                     font: .italicSystemFont(ofSize: 24), color: .darkGray)
        }

        // North arrow
        let arrowX = mapRect.maxX - 95
        let arrowY = mapRect.minY + 110
        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: arrowX, y: arrowY))
        arrow.addLine(to: CGPoint(x: arrowX - 32, y: arrowY + 80))
        arrow.addLine(to: CGPoint(x: arrowX, y: arrowY + 64))
        arrow.addLine(to: CGPoint(x: arrowX + 32, y: arrowY + 80))
        arrow.closeSubpath()
        context.setFillColor(UIColor.black.cgColor)
        context.addPath(arrow)
        context.fillPath()
        drawText("N", rect: CGRect(x: arrowX - 25, y: arrowY - 43, width: 50, height: 36),
                 font: .boldSystemFont(ofSize: 30), color: .black)

        // Approximate scale bar at map centre latitude.
        let metersPerDegree = 111_320.0 * cosLat
        let metersPerPixel = lonSpan * metersPerDegree / Double(mapRect.width)
        let targetMeters = metersPerPixel * 260
        let scaleMeters = niceScale(targetMeters)
        let pixels = CGFloat(scaleMeters / metersPerPixel)
        let scaleX = mapRect.minX + 55
        let scaleY = mapRect.maxY - 70
        context.setStrokeColor(UIColor.black.cgColor)
        context.setLineWidth(8)
        context.move(to: CGPoint(x: scaleX, y: scaleY))
        context.addLine(to: CGPoint(x: scaleX + pixels, y: scaleY))
        context.strokePath()
        context.setLineWidth(5)
        for x in [scaleX, scaleX + pixels] {
            context.move(to: CGPoint(x: x, y: scaleY - 14))
            context.addLine(to: CGPoint(x: x, y: scaleY + 14))
        }
        context.strokePath()
        let label = scaleMeters >= 1000 ? String(format: "%.1f km", scaleMeters / 1000) : String(format: "%.0f m", scaleMeters)
        drawText(label, rect: CGRect(x: scaleX, y: scaleY - 52, width: pixels + 40, height: 34),
                 font: .systemFont(ofSize: 24), color: .black)

        context.setStrokeColor(UIColor.lightGray.cgColor)
        context.setLineWidth(2)
        context.move(to: CGPoint(x: 100, y: 1570))
        context.addLine(to: CGPoint(x: 2300, y: 1570))
        context.strokePath()
        drawText("Layers: \(visible.count)   •   Features: \(visible.reduce(0) { $0 + $1.features.count })",
                 rect: CGRect(x: 100, y: 1590, width: 1500, height: 45),
                 font: .systemFont(ofSize: 22), color: .darkGray)
    }

    private static func drawText(_ value: String, rect: CGRect, font: UIFont, color: UIColor) {
        (value as NSString).draw(
            in: rect,
            withAttributes: [
                .font: font,
                .foregroundColor: color
            ]
        )
    }

    private static func niceScale(_ value: Double) -> Double {
        guard value.isFinite, value > 0 else { return 1000 }
        let power = pow(10, floor(log10(value)))
        let fraction = value / power
        let nice = fraction >= 5 ? 5.0 : (fraction >= 2 ? 2.0 : 1.0)
        return nice * power
    }
}

struct LayoutExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf, .png] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
