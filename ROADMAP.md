# aGIS iOS feature parity roadmap

This checklist tracks the Android aGIS source and the broader offline-first GIS target. A checked item means code is present in the iOS repository; it does not mean every file format and real-world dataset has been runtime-tested.

## Map and workspace

- [x] Native MapKit map workspace.
- [x] Road, Satellite and Hybrid map styles.
- [x] Map center coordinate and zoom readout, compass, scale and pitch controls.
- [x] User-location control.
- [x] Contents panel with layer visibility, reorder and removal.
- [x] Layer properties: name, colour, opacity, visibility and dataset metadata.
- [x] Zoom to layer.
- [x] Map placemarks: create at map center, render, zoom to and delete.
- [x] Persist placemarks with the project.
- [ ] Custom OSM/Esri online basemap providers with attribution.
- [ ] No-basemap mode and user-selected tile URL providers.
- [ ] Full landscape-first iPad ribbon/panels with touch-resizable Contents and Geoprocessing panes.

## Data access and interoperability

- [x] Local app storage and layer registration.
- [x] GeoJSON Feature and FeatureCollection reader and export.
- [x] Point, MultiPoint, LineString, MultiLineString, Polygon, MultiPolygon and GeometryCollection map rendering.
- [x] KML import/export for basic point, line and polygon geometries.
- [x] KMZ archive import and export.
- [x] Shapefile import from selected SHP plus matching DBF/SHX/PRJ/CPG sidecars.
- [x] Shapefile ZIP import/export.
- [x] GeoPackage vector feature-table discovery, read and export.
- [x] File Geodatabase feature-class discovery and read, with CRS transformation to WGS84.
- [x] GeoTIFF load/warp through GDALKit and display on the MapKit canvas.
- [x] Raster preview and layer opacity styling.
- [x] Open user-supplied offline MBTiles files in a MapKit tile-overlay view.
- [ ] GeoPackage in-place write-back and raster tile-table rendering.
- [ ] File Geodatabase write-back and advanced dataset edit support.
- [ ] Raster renderer: grayscale, user-selected RGB bands, percent clip/histogram stretch, colour ramps and NoData transparency.
- [ ] Repair/relink missing sources and more robust project-relative data-path management.
- [ ] Download/manage offline map regions and cache online basemap tiles.

## Projects and attributes

- [x] Versioned .agis portable ZIP project bundles.
- [x] Embed vector and raster source datasets plus raster caches in projects.
- [x] Persist layer order, visibility, source paths, CRS labels and raster opacity.
- [x] Persist map center, zoom, basemap and placemarks.
- [x] Backward-compatible open for older JSON-only aGIS projects.
- [x] Attribute table search.
- [x] Sort by feature name or any attribute field, ascending/descending.
- [x] Add fields, preserve number/boolean types where valid, edit values, delete fields and delete features.
- [ ] Multi-expression attribute filtering, field calculator, unique-value summaries and persistent selected-row state.
- [x] Undo/redo editing history for supported in-session layer edits.
- [ ] Autosave, crash recovery and persistent edit history across app restarts.

## Digitizing and editing

- [x] Create Point, LineString and Polygon layers.
- [x] Digitize Point features by tap and line/polygon features by sketch vertices.
- [x] Undo last sketch vertex and finish/cancel a sketch.
- [x] Basic snapping to existing vector vertices.
- [x] Move selected feature by east/north offsets.
- [x] Move an individual geometry vertex.
- [x] Geometry coordinate/ring validation.
- [x] Delete selected features.
- [ ] Map-based feature selection and direct drag-to-edit interaction.
- [ ] Multipart geometry editing, topology rules, snapping tolerance settings and snapping to raster/edge.
- [ ] Write edited features back into the original Shapefile/GeoPackage/FileGDB dataset.

## Coordinate reference systems and vector processing

- [x] Use GISTools/PROJ-backed transformations in vector import and processing paths.
- [x] Metric vector Buffer with optional dissolve.
- [x] Clip by layer bounding extent.
- [x] Merge vector layers.
- [x] Dissolve polygons by attribute.
- [x] Polygon Intersection, Difference and Union.
- [x] Convex Hull.
- [ ] CRS search/selection UI and per-layer coordinate-system inspection tools.
- [ ] Full geometry repair, topology checking and spatial indexes.
- [ ] Additional spatial selection and nearest-feature query tools.

## Raster analysis and remote sensing

- [x] Raster band calculator: Add, Subtract, Multiply and Divide.
- [x] NDVI, NDBI, SAVI, NDWI and MNDWI.
- [x] Equal-interval reclassification (2–32 integer classes).
- [x] DEM Slope, Aspect and Hillshade.
- [ ] Multi-band RGB/false-colour composite renderer and band selector.
- [ ] Raster reproject, resample and clip tools in the toolbox.
- [ ] Raster-to-polygon, polygon-to-raster and zonal statistics.
- [ ] Curvature, TWI, SPI, TRI and additional terrain derivatives.
- [ ] LST, UHI, UTFVI and thermal remote-sensing workflow.
- [ ] Classification, histogram/statistics panels and NoData-aware raster algebra across multiple inputs.
- [ ] Processing queue with progress, cancellation, output management and history.

## Layout and automation

- [x] Layout export as PNG and PDF.
- [x] Map frame, legend, north arrow, scale bar and title.
- [ ] Multi-page layouts, configurable paper sizes, grid/graticule, dynamic text and layout templates.
- [ ] Python processing console/package strategy compatible with iOS sandbox restrictions.
- [ ] Processing model builder and scriptable workflows.

## Engineering and release

- [x] SwiftUI iOS application and XcodeGen project.
- [x] GitHub Actions arm64 Simulator build.
- [x] GitHub Actions generic iOS device build.
- [x] GDALKit/PROJ and SQLite/GeoPackage dependencies.
- [ ] Runtime testing on representative GeoJSON, KML/KMZ, SHP/ZIP, GPKG, FileGDB, GeoTIFF and MBTiles sample datasets.
- [ ] Performance/memory profiling on iPhone and iPad.
- [ ] Signed IPA and TestFlight release workflow.

## Known constraints

- Android ARM64 GDAL binaries cannot be reused as iOS libraries; this app links a separate Apple-platform GDALKit XCFramework.
- Editing operations update the project layer. Source-file overwrite/write-back is not yet implemented.
- The iOS Simulator and generic device targets have CI builds, but that is compile validation, not a substitute for runtime testing on a physical device with sample GIS data.
- A Python runtime and full parity for every Android toolbox feature remain outstanding.
