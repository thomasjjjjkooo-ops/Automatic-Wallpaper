// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AutoWallpaper",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "AutoWallpaper", targets: ["AutoWallpaper"])
    ],
    targets: [
        .target(
            name: "AutoWallpaperCore",
            path: "Sources/AutoWallpaperCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "AutoWallpaper",
            dependencies: ["AutoWallpaperCore"],
            path: "Sources/AutoWallpaper",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("MapKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "AutoWallpaperCoreTests",
            dependencies: ["AutoWallpaperCore"],
            path: "Tests/AutoWallpaperCoreTests"
        )
    ]
)
