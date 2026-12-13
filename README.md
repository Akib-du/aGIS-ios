# aGIS for iOS

Native iPhone and iPad GIS application being developed toward feature parity with the Android aGIS project in Akib-du/agis.

## Implemented in the current source

- **Map workspace:** native MapKit canvas, road/satellite/hybrid map styles, map coordinate and zoom readout, compass, scale, pitch and user-location controls.
- **Layers:** Contents panel, visibility, reorder, remove, properties, layer colour, raster opacity and zoom-to-layer.
- **Bookmarks:** add a placemark at the current map center, show it on the map, zoom to it, delete it, and save/restore it with the project.
- **Vector data:** GeoJSON, KML (Point/MultiPoint/LineString/MultiLineString/Polygon/MultiPolygon), KMZ, Shapefile sidecar bundles, Shapefile ZIP bundles, GeoPackage feature tables and File Geodatabase feature classes.
- **Vector export:** GeoJSON, KML, KMZ, Shapefile ZIP and GeoPackage.
- **Raster data:** GDALKit/PROJ GeoTIFF load and reprojection, raster image overlay on the map, raster preview and opacity styling.
- **Offline maps:** local MBTiles inspection and tile display using a native MapKit tile overlay.
- **Projects:** portable .agis ZIP bundles with embedded vector/raster source datasets, raster caches, layer order/visibility/styling, map view state and placemarks. Older JSON project documents are still read.
- **Attribute table:** search, ascending/descending sort by feature name or field, add fields, typed attribute editing, delete a field and delete a feature.
- **Digitizing/editing:** create Point/LineString/Polygon layers, sketch vertices, undo the last sketch vertex, snapping, move a feature, move an individual vertex, validate geometry and delete features. Undo/redo is kept in the editing session.
- **Vector geoprocessing:** Buffer, Clip by extent, Merge, Dissolve, Intersection, Difference, Union and Convex Hull.
- **Raster analysis:** NDVI, NDBI, SAVI, NDWI, MNDWI, two-band arithmetic, equal-interval reclassification (2–32 classes), Slope, Aspect and Hillshade.
- **Layout:** export a map layout as PNG or PDF with map frame, legend, north arrow, scale bar and title.
- **Build:** GitHub Actions builds the iOS Simulator application and a generic iOS device target on macOS.

## Important limitations

This is an actively developed GIS application, not yet a complete replacement for Android aGIS. The repository has native modules and CI build validation, but real datasets still need end-to-end runtime testing on iPhone/iPad. Vector edits are held in the aGIS project layer and exported as a new dataset; the original Shapefile/GeoPackage/FileGDB is not overwritten in place.

The raster pipeline currently provides a rendered image overlay and opacity control, but not a full multi-band renderer with user-selectable RGB bands, colour-ramp editor and NoData styling. Raster calculations include the listed indices and arithmetic, but LST/UHI/UTFVI, TWI/SPI, curvature, zonal statistics and several advanced terrain/spatial-statistics workflows remain outstanding. Python processing is not yet included. Custom OSM/Esri basemaps and offline region download are not yet integrated; MBTiles files supplied by the user can be opened as offline maps.

The exact feature status is tracked in ROADMAP.md. An item marked complete indicates code is implemented; it does not imply that every dataset or edge case has been runtime-tested.

## Technology

- Swift 5.9, SwiftUI and MapKit
- GISTools and GISToolsShapefile for Swift-native vector geometry and Shapefile operations
- GISToolsGeoPackage for GeoPackage vector tables
- GDALKit Apple-platform XCFramework for GDAL/PROJ raster processing
- ZIPFoundation for portable projects, KMZ and Shapefile ZIP archives
- XcodeGen and GitHub Actions on macOS
- iOS 17 deployment target

The Android GDAL binaries are not usable in an iOS app. iOS uses a separately packaged Apple-platform GDALKit XCFramework. GeoPackage's SQLite system-library lookup is directed to the selected Apple SDK in the build workflow.

## Build

The GitHub Actions workflow builds the arm64 iOS Simulator app and generic iOS device target on pushes to main, pull requests and manual dispatch.

To build locally on macOS:

    brew install xcodegen
    xcodegen generate
    export PKG_CONFIG_PATH="$PWD/build-support/pkgconfig"
    xcodebuild -project aGIS.xcodeproj -scheme aGIS -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
    xcodebuild -project aGIS.xcodeproj -scheme aGIS -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build

## Distribution

The Actions artifact is an iOS Simulator .app; it is not an installable iPhone/iPad IPA. A signed device archive, IPA, TestFlight or App Store distribution requires Apple signing credentials and the appropriate Apple Developer account setup.
