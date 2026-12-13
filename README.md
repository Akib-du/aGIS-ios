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
- Shapefile reading from a selected SHP plus its DBF/SHX/PRJ/CPG sidecars.
- GeoPackage feature-table discovery and vector feature loading.
- GDALKit-backed GeoTIFF loading, EPSG:3857 cache creation and a separate raster preview.
- Metric vector Buffer processing with optional dissolve, using GISTools.
- GitHub Actions builds for arm64 iOS Simulator and generic iOS device targets.

**Important:** This is still an early GIS application, not complete Android aGIS parity. Shapefile sidecar bundles and GeoPackage vector tables can be decoded. GeoTIFF files are loaded by GDALKit/PROJ and can be inspected in a separate raster-preview screen, but they are not yet overlaid on the main map canvas. KML is currently limited to Point and LineString placemarks; KMZ and File Geodatabase are not yet supported. Vector Buffer is implemented; other vector analyses, raster calculator and remote-sensing indices, DEM terrain tools, full geometry editing/snapping, layout export, offline basemap downloads and Python processing remain unfinished. See ROADMAP.md for the complete status.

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

The app uses GISTools for Swift-native vector operations, Shapefile coding and GeoPackage feature tables, plus GDALKit's Apple-platform XCFramework for GDAL/PROJ raster processing. Android GDAL binaries from the companion repository cannot be linked into iOS. GeoPackage's SQLite system-library lookup is redirected to the selected Apple SDK by the build workflow.

## Build

The GitHub Actions workflow builds the Simulator application on pushes to main, pull requests and manual workflow dispatch.

To build locally on macOS:

    brew install xcodegen
    xcodegen generate
    export PKG_CONFIG_PATH="$PWD/build-support/pkgconfig"
    xcodebuild -project aGIS.xcodeproj -scheme aGIS -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
    xcodebuild -project aGIS.xcodeproj -scheme aGIS -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build

## Distribution

The Actions artifact is an iOS Simulator .app; it is not an installable iPhone/iPad IPA. Physical-device installation and TestFlight/App Store distribution require an iOS device build, Apple signing credentials and the appropriate Apple Developer account setup.
