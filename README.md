# aGIS for iOS

Native iPhone and iPad GIS application being developed toward feature parity with the Android aGIS project in Akib-du/agis.

## Implemented in the current source

- **Map workspace:** native MapKit canvas, Road/Satellite/Hybrid styles, map coordinate and zoom readout, compass, scale, pitch and user-location controls.
- **Online/offline maps:** separate XYZ tile-map viewer for OpenStreetMap and Esri World Imagery with attribution; open user-supplied MBTiles through a native MapKit tile overlay.
- **Layers:** Contents panel, visibility, reorder, remove, properties, layer colour, raster opacity and Zoom to Layer.
- **Bookmarks:** add placemarks at the map center, render, zoom to, delete and persist with the project.
- **Coordinate systems:** coordinate transform inspector from WGS84 latitude/longitude to common EPSG codes, including Bangladesh UTM zones 45N/46N/47N, Web Mercator and user-entered EPSG codes.
- **Vector data:** GeoJSON, KML, KMZ, Shapefile sidecar bundles, Shapefile ZIP bundles, GeoPackage feature tables and File Geodatabase feature classes.
- **Vector export:** GeoJSON, KML, KMZ, Shapefile ZIP and GeoPackage.
- **Raster data:** GDALKit/PROJ GeoTIFF loading/reprojection, rendered raster overlay on the main map, preview and opacity styling.
- **Projects:** portable .agis ZIP bundles with embedded vector/raster source data, raster caches, layer state/styling, map view state and placemarks. Older JSON project documents remain readable.
- **Attribute table:** search, ascending/descending sort by feature name or field, add/delete fields, typed attribute editing and feature deletion.
- **Digitizing/editing:** create Point/LineString/Polygon layers, sketch vertices, undo the last sketch vertex, basic snapping, move a feature, move an individual vertex, validate geometry, delete features and session undo/redo.
- **Vector geoprocessing:** Buffer, Clip by extent, Merge, Dissolve, Intersection, Difference, Union and Convex Hull.
- **Raster indices/calculator:** NDVI, NDBI, SAVI, NDWI, MNDWI and two-band Add/Subtract/Multiply/Divide.
- **Raster processing:** equal-interval reclassification (2–32 classes), GDAL Warp reprojection/resampling (nearest, bilinear, cubic, Lanczos), and NoData-aware raster output.
- **Terrain/hydrology:** Slope, Aspect, Hillshade, TRI, TPI, Roughness, Profile Curvature, Plan Curvature, TWI and SPI.
- **Thermal remote sensing:** Landsat Level-1 radiance-calibrated LST with emissivity correction; Landsat Level-2 surface-temperature scaling; rural-reference UHI anomaly and UTFVI.
- **Layout:** PNG/PDF map layout export with map frame, legend, north arrow, scale bar and title.
- **Build:** GitHub Actions builds the arm64 iOS Simulator app and generic iOS device target on macOS.

## Tool input requirements and limitations

- Landsat Level-1 LST requires radiance multiplier/add, K1/K2, wavelength and emissivity from the selected product's metadata. Level-2 temperature scale/offset must be confirmed against the product metadata. The common ST_B10 scale/offset is shown as an editable starting value, not a universal constant.
- UHI anomaly is calculated as pixel LST minus a user-supplied rural reference mean; choosing the reference area is the analyst's responsibility. UTFVI is calculated as (LST in K - mean LST in K) / mean LST in K.
- TWI/SPI require aligned slope-in-degrees and flow-accumulation rasters with matching dimensions, geotransform and CRS. Cell size is supplied in metres.
- Curvature requires a north-up DEM in a suitable projected CRS whose horizontal units are metres. It uses a 3x3 finite-difference neighbourhood; edge and NoData neighbourhoods remain NoData.
- The XYZ provider viewer and MBTiles viewer open in separate map views. Downloading/cache-managing arbitrary offline regions is not yet included.
- The main raster display supports a rendered overlay and opacity, but a full RGB band-combination/false-colour renderer, histogram stretch, editable colour ramps and NoData styling are not yet complete.
- Vector edits change the project layer and can be exported as a new dataset; the original Shapefile/GeoPackage/FileGDB is not overwritten in place.
- File Geodatabase, Shapefile, GeoPackage, KMZ, thermal and terrain workflows still need end-to-end runtime testing with representative datasets on physical iPhone/iPad hardware.

This is an actively developed GIS application, not yet a complete replacement for every Android aGIS feature. A checked roadmap item means code is present; it does not imply that every dataset or edge case has been runtime-tested. See ROADMAP.md for the full status.

## Technology

- Swift 5.9, SwiftUI and MapKit
- GISTools and GISToolsShapefile for Swift-native vector geometry and Shapefile operations
- GISToolsGeoPackage for GeoPackage vector tables
- GDALKit Apple-platform XCFramework for GDAL/PROJ raster processing
- ZIPFoundation for portable projects, KMZ and Shapefile ZIP archives
- XcodeGen and GitHub Actions on macOS
- iOS 17 deployment target

Android GDAL binaries cannot be linked into iOS. This app uses a separately packaged Apple-platform GDALKit XCFramework. GeoPackage's SQLite system-library lookup is directed to the selected Apple SDK in the build workflow.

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
