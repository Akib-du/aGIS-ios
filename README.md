# aGIS for iOS

A native iPhone and iPad GIS application, developed separately from the Android edition.

## Current status

This repository contains the initial SwiftUI application foundation and an XcodeGen project definition. It is **not yet a full GIS application**. The current map workspace is a UI prototype; real geospatial rendering, data I/O, editing, and analysis are planned as separate implementation stages.

## Planned direction

- Native SwiftUI interface for iPhone and iPad
- Map workspace with layer/contents panel and project structure
- Offline-first project and data management
- Vector formats: GeoPackage, GeoJSON, Shapefile, and KML/KMZ
- Raster formats: GeoTIFF and other GDAL-supported formats where iOS builds permit
- Coordinate reference systems and projections through PROJ
- Geometry operations and spatial analysis through compatible native libraries
- iPad multi-panel workspace and touch-friendly iPhone layout

## Technology

- Swift and SwiftUI
- XcodeGen project specification
- iOS 17 deployment target (initial baseline)
- Native GIS dependencies will be integrated only after validating iOS packaging, licensing, and device compatibility. GDAL/PROJ/GEOS support is not included in this first scaffold.

## Build

Requires macOS, Xcode, and XcodeGen.

```bash
brew install xcodegen
xcodegen generate
open aGIS.xcodeproj
```

Or build for an iOS Simulator:

```bash
xcodebuild -project aGIS.xcodeproj -scheme aGIS -destination 'platform=iOS Simulator,name=iPhone 16' build
```

## Repository layout

- `Sources/aGISApp/` — SwiftUI app and workspace
- `project.yml` — XcodeGen project definition
- `.github/workflows/ios-build.yml` — simulator build validation

## Distribution

Installing on a physical iPhone/iPad and distributing through TestFlight or the App Store requires Apple signing credentials and the appropriate Apple Developer account setup.
