# aGIS for iOS

Native iPhone and iPad GIS application intended to reach feature parity with the Android aGIS project in Akib-du/agis.

## Current implementation status

This repository is an actively developed native SwiftUI application. The current working baseline includes:

- iOS/iPadOS map workspace using MapKit.
- Contents panel with layer visibility, selection, reorder and removal.
- Local import staging in the app's Documents directory.
- GeoJSON Feature and FeatureCollection import, including arbitrary feature properties.
- Map drawing for Point, MultiPoint, LineString, MultiLineString, Polygon, MultiPolygon and GeometryCollection components supported by the current renderer.
- Editable attribute table with search, new fields and per-feature deletion.
- GeoJSON export for the selected vector layer.
- Versioned .agis JSON project save/open for loaded vector features, layer state and map view.
- Basic KML Point/LineString import and export.
- MapKit Road/Satellite/Hybrid styles, coordinate readout and location control.
- Point, LineString and Polygon digitizing.
- Layer properties, display colour and Zoom to Layer.
- GitHub Actions build for the iOS Simulator.

**Important:** This is not yet a full GIS engine. Shapefile, GeoPackage, File Geodatabase, KMZ and raster files may be copied into local app storage and listed, but they are not yet decoded or rendered. KML handling is currently limited to Point and LineString placemarks. GDAL, PROJ, GEOS, a raster pipeline, digitizing, full editing, geoprocessing, remote-sensing tools and print layout are not yet integrated. See ROADMAP.md for the parity checklist.

## Target feature set

The parity target is based on the functionality and documented limitations of the Android aGIS 1.5.0 source:

- **Map:** map canvas, basemap selection, map properties, coordinate readout, zoom, location and placemarks.
- **Vector data:** GeoJSON, KML/KMZ, GeoPackage, Shapefile bundles and File Geodatabase; layer discovery; attribute tables; export.
- **Raster data:** GeoTIFF and GDAL-readable raster preview, band display, stretch and NoData transparency.
- **Editing:** create vector layers, digitize points/lines/polygons, select and edit features and attributes, delete features and edit geometry.
- **Projects:** portable versioned .agis project format with view state, layer state and data references.
- **Analysis:** vector buffer, clip, merge, reprojection and format conversion; raster calculator, reproject, resample, raster-to-polygon and vector-to-raster.
- **Layout:** map frame, legend, north arrow, scale bar, text and image export.
- **Advanced engine:** offline-first data handling, GDAL/OGR, PROJ, GEOS, spatial database support and a Python processing environment where iOS packaging permits.

## Technology

- Swift 5.9 and SwiftUI
- MapKit for the native map workspace and currently rendered GeoJSON
- XcodeGen project specification
- iOS 17 deployment target
- GitHub Actions on macOS to build the iOS Simulator application

The Android GDAL binaries in the companion repository are Android ARM64 builds and cannot be linked into an iOS app. The iOS GIS engine must be packaged separately for Apple platforms. Native library integration will be validated for iOS architecture, simulator/device slices, licensing and app size before it is treated as available.

## Build

The GitHub Actions workflow builds the Simulator application on pushes to main, pull requests and manual workflow dispatch.

To build locally on macOS:

    brew install xcodegen
    xcodegen generate
    xcodebuild -project aGIS.xcodeproj -scheme aGIS -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

## Distribution

The Actions artifact is an iOS Simulator .app; it is not an installable iPhone/iPad IPA. Physical-device installation and TestFlight/App Store distribution require an iOS device build, Apple signing credentials and the appropriate Apple Developer account setup.
