import Foundation
import GISTools

struct CoordinateTransformResult {
    let sourceLatitude: Double
    let sourceLongitude: Double
    let targetEPSG: Int
    let easting: Double
    let northing: Double
    let targetCRSName: String
}

enum CoordinateTransformError: LocalizedError {
    case invalidCoordinate
    case unsupportedEPSG(Int)

    var errorDescription: String? {
        switch self {
        case .invalidCoordinate:
            return "Enter a valid latitude (-90…90) and longitude (-180…180)."
        case .unsupportedEPSG(let code):
            return "EPSG:\(code) is not available in the installed GISTools projection registry."
        }
    }
}

enum CoordinateTransformService {
    static func convert(latitude: Double, longitude: Double, targetEPSG: Int) throws -> CoordinateTransformResult {
        guard latitude.isFinite, longitude.isFinite,
              (-90.0...90.0).contains(latitude),
              (-180.0...180.0).contains(longitude) else {
            throw CoordinateTransformError.invalidCoordinate
        }
        guard let target = Projection(srid: targetEPSG) else {
            throw CoordinateTransformError.unsupportedEPSG(targetEPSG)
        }

        let source = Coordinate3D(latitude: latitude, longitude: longitude)
        let converted = source.projected(to: target)
        guard converted.x.isFinite, converted.y.isFinite else {
            throw CoordinateTransformError.unsupportedEPSG(targetEPSG)
        }
        return CoordinateTransformResult(
            sourceLatitude: latitude,
            sourceLongitude: longitude,
            targetEPSG: targetEPSG,
            easting: converted.x,
            northing: converted.y,
            targetCRSName: target.description
        )
    }
}
