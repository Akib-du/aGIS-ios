# aGIS iOS parity roadmap

This checklist tracks the Android aGIS source's documented 1.5.0 capabilities and the additional offline-first direction for iOS. A checked item means it is implemented in the iOS repository, not merely present in the UI.

## Map and workspace

- [x] Native MapKit map workspace.
- [x] Contents panel: layer visibility, selection, reorder and remove.
- [x] Layer properties: rename, display colour, visibility and dataset metadata.
- [x] Zoom to loaded vector layer.
- [x] Native basemap selector: Road, Satellite and Hybrid.
- [x] Map center coordinate readout, zoom-scale tracking and user-location map control.
- [ ] OpenStreetMap/Esri-specific basemap services with attribution and no-basemap mode.
- [ ] Map coordinate readout, scale/zoom controls and map properties.
- [ ] Current-location permission flow and placemark creation.
- [ ] Landscape iPad workspace with resizable Contents and Geoprocessing panels.
- [ ] Offline basemap/tile-region storage.

## Data access and interoperability

- [x] Local app storage and layer registration.
- [x] GeoJSON Feature and FeatureCollection reader.
- [x] GeoJSON Point, MultiPoint, LineString, MultiLineString, Polygon, MultiPolygon and GeometryCollection drawing.
- [x] GeoJSON export for the selected vector layer.
- [x] KML Point/LineString import and export.
- [x] Basic KML Point and LineString import/export.
- [ ] KMZ archive import and export, plus broader KML geometry coverage.
- [ ] Shapefile import from ZIP with SHP/SHX/DBF/PRJ sidecars and Shapefile export.
- [ ] GeoPackage layer discovery, read and write.
- [ ] File Geodatabase folder import and feature-class discovery.
- [ ] GeoTIFF and GDAL-supported raster inspection and preview.
- [ ] Raster styling: grayscale, RGB band selection, stretch, colour ramps and NoData transparency.
- [ ] Data source repair, relinking and project-relative paths.

## Projects and attributes

- [x] Versioned .agis JSON project save/open for vector features and map-view state.
- [x] Persist vector layer names, order, visibility, geometry, attributes and CRS label in project.
- [x] Attribute table display and attribute-value editing for loaded GeoJSON.
- [ ] Persist referenced source data and raster layers in portable projects.
- [x] Add fields, search records and delete individual features in the attribute table.
- [ ] Sort/filter records with multiple expressions and persistent table selection.
- [ ] Undo/redo history and autosave/recovery.

## Digitizing and editing

- [x] Create Point, LineString and Polygon layers.
- [x] Digitize Point features by tapping and LineString/Polygon vertices with Finish/Stop controls.
- [ ] Sketch undo/redo, multipart digitizing, and snapping.
- [ ] Select a feature from the map and edit its attributes.
- [ ] Move/scale features and edit vertices.
- [ ] Geometry validation, snapping and topology tools.
- [ ] Write edits back to supported source datasets.

## Coordinate reference systems and processing

- [ ] PROJ-backed CRS search, inspection and coordinate transformation.
- [ ] Vector Buffer, Clip, Merge and Dissolve.
- [ ] Spatial selection, intersection, difference and union.
- [ ] Raster calculator and band math.
- [ ] Raster reproject, resample, clip and reclassify.
- [ ] Raster-to-polygon and vector-to-raster conversion.
- [ ] GDAL/OGR driver availability and dataset inspection panel.
- [ ] GEOS-backed robust geometry operations.

## Remote sensing and terrain

- [ ] Raster band combination and spectral-index tools: NDVI, NDBI, SAVI, NDWI and MNDWI.
- [ ] LST, UHI/UTFVI and related raster workflows.
- [ ] DEM terrain tools: slope, aspect, curvature, hillshade, TWI and SPI.
- [ ] Zonal statistics, raster statistics and spatial-statistics tools.
- [ ] Offline processing queue, progress, cancellation and output management.

## Layout and automation

- [ ] Layout workspace with map frame, legend, north arrow, scale bar and text.
- [ ] PNG/PDF layout export.
- [ ] Python processing console and compatible package strategy for iOS.
- [ ] Processing toolbox search, parameters, tool history and model/workflow support.

## Engineering and release

- [x] SwiftUI iOS app target and XcodeGen project.
- [x] GitHub Actions iOS Simulator build.
- [ ] iOS-native GDAL/OGR, PROJ, GEOS and SQLite/GeoPackage dependency build.
- [ ] Unit tests with sample GeoJSON, GeoPackage, Shapefile and GeoTIFF fixtures.
- [ ] Device testing on iPhone and iPad; memory/performance profiling.
- [ ] Signed device archive, IPA/TestFlight and release automation.

## Constraints to resolve

The Android app's existing GDAL binaries are built for Android ARM64 and are not usable as iOS libraries. The iOS build needs separately compiled Apple-platform binaries or another compatible packaging route. The Android source also documents limitations such as no original-dataset write-back for vector edits, no complete raster-processing engine and no offline basemap download; these limitations are not silently treated as completed features in the iOS parity target.
