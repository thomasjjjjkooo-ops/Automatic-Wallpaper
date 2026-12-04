import Foundation

public enum SystemWallpaperCategory: String, CaseIterable, Identifiable, Sendable {
    case builtIn
    case dynamicOrMore
    case solidColors

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .builtIn: return L10n.t("sysCat.builtIn")
        case .dynamicOrMore: return L10n.t("sysCat.dynamic")
        case .solidColors: return L10n.t("sysCat.solid")
        }
    }
}

public struct SystemWallpaperEntry: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public var name: String
    public var path: String
    public var previewPath: String
    public var category: SystemWallpaperCategory
    public var isDynamic: Bool

    public init(
        name: String,
        path: String,
        previewPath: String,
        category: SystemWallpaperCategory,
        isDynamic: Bool = false
    ) {
        self.name = name
        self.path = path
        self.previewPath = previewPath
        self.category = category
        self.isDynamic = isDynamic
    }
}

public enum SystemWallpaperCatalog {
    public static let systemDesktopPicturesPath = "/System/Library/Desktop Pictures"
    public static let libraryDesktopPicturesPath = "/Library/Desktop Pictures"
    public static let mobileAssetsPath = "/System/Library/AssetsV2/com_apple_MobileAsset_DesktopPicture"

    /// Resolves a previewable image path for any wallpaper (including `.madesktop` plists).
    public static func resolvePreviewPath(for path: String) -> String {
        let url = URL(fileURLWithPath: path)
        guard url.pathExtension.lowercased() == "madesktop" else {
            return path
        }
        if let dict = NSDictionary(contentsOf: url) as? [String: Any],
           let thumb = dict["thumbnailPath"] as? String,
           FileManager.default.fileExists(atPath: thumb) {
            return thumb
        }
        // Fallback convention: .thumbnails/<baseName>.heic
        let baseName = url.deletingPathExtension().lastPathComponent
        let candidate = url.deletingLastPathComponent()
            .appendingPathComponent(".thumbnails")
            .appendingPathComponent("\(baseName).heic").path
        if FileManager.default.fileExists(atPath: candidate) {
            return candidate
        }
        return path
    }

    /// Discovers built-in macOS wallpapers across system directories.
    public static func discoverAll() -> [SystemWallpaperEntry] {
        let fm = FileManager.default
        var entries: [SystemWallpaperEntry] = []
        var seenPaths = Set<String>()

        // Index already-downloaded MobileAsset desktop pictures by base filename (lowercase)
        let downloadedAssets = discoverDownloadedMobileAssets()

        // 1. Direct full-resolution images in /System/Library/Desktop Pictures
        let rootURL = URL(fileURLWithPath: systemDesktopPicturesPath)
        if let rootFiles = try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for fileURL in rootFiles {
                let ext = fileURL.pathExtension.lowercased()
                let standardized = fileURL.standardizedFileURL.path
                let baseName = fileURL.deletingPathExtension().lastPathComponent

                if WallpaperFileImporter.imageExtensions.contains(ext) {
                    if seenPaths.insert(standardized).inserted {
                        entries.append(SystemWallpaperEntry(
                            name: baseName,
                            path: standardized,
                            previewPath: standardized,
                            category: .builtIn,
                            isDynamic: ext == "heic"
                        ))
                    }
                } else if ext == "madesktop" {
                    let plist = (NSDictionary(contentsOf: fileURL) as? [String: Any]) ?? [:]
                    let isDynamic = (plist["isDynamic"] as? Bool) ?? false
                    let mobileAssetID = (plist["mobileAssetID"] as? String) ?? baseName
                    let thumbPath = resolvePreviewPath(for: standardized)

                    // Prefer downloaded local full-res image if present; otherwise use .madesktop directly.
                    let resolvedPath = downloadedAssets[mobileAssetID.lowercased()]
                        ?? downloadedAssets[baseName.lowercased()]
                        ?? standardized

                    if seenPaths.insert(resolvedPath).inserted {
                        entries.append(SystemWallpaperEntry(
                            name: baseName,
                            path: resolvedPath,
                            previewPath: FileManager.default.fileExists(atPath: thumbPath) ? thumbPath : resolvedPath,
                            category: downloadedAssets[mobileAssetID.lowercased()] != nil ? .builtIn : .dynamicOrMore,
                            isDynamic: isDynamic
                        ))
                    }
                }
            }
        }

        // 2. Hidden .wallpapers subfolders (e.g. Sonoma Horizon.heic)
        let hiddenWallpapersURL = rootURL.appendingPathComponent(".wallpapers")
        if let enumerator = fm.enumerator(
            at: hiddenWallpapersURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator {
                let name = fileURL.lastPathComponent
                if name.localizedCaseInsensitiveContains("thumbnail") { continue }
                let ext = fileURL.pathExtension.lowercased()
                guard WallpaperFileImporter.imageExtensions.contains(ext) else { continue }
                let standardized = fileURL.standardizedFileURL.path
                if seenPaths.insert(standardized).inserted {
                    entries.append(SystemWallpaperEntry(
                        name: fileURL.deletingPathExtension().lastPathComponent,
                        path: standardized,
                        previewPath: standardized,
                        category: .builtIn,
                        isDynamic: ext == "heic"
                    ))
                }
            }
        }

        // 3. /Library/Desktop Pictures (if present)
        let libraryURL = URL(fileURLWithPath: libraryDesktopPicturesPath)
        if let libFiles = try? fm.contentsOfDirectory(
            at: libraryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for fileURL in libFiles {
                let ext = fileURL.pathExtension.lowercased()
                guard WallpaperFileImporter.imageExtensions.contains(ext) else { continue }
                let standardized = fileURL.standardizedFileURL.path
                if seenPaths.insert(standardized).inserted {
                    entries.append(SystemWallpaperEntry(
                        name: fileURL.deletingPathExtension().lastPathComponent,
                        path: standardized,
                        previewPath: standardized,
                        category: .builtIn,
                        isDynamic: ext == "heic"
                    ))
                }
            }
        }

        // 4. Solid Colors
        let solidColorsURL = rootURL.appendingPathComponent("Solid Colors")
        if let solidFiles = try? fm.contentsOfDirectory(
            at: solidColorsURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for fileURL in solidFiles {
                let ext = fileURL.pathExtension.lowercased()
                guard WallpaperFileImporter.imageExtensions.contains(ext) else { continue }
                let standardized = fileURL.standardizedFileURL.path
                if seenPaths.insert(standardized).inserted {
                    entries.append(SystemWallpaperEntry(
                        name: fileURL.deletingPathExtension().lastPathComponent,
                        path: standardized,
                        previewPath: standardized,
                        category: .solidColors,
                        isDynamic: false
                    ))
                }
            }
        }

        return entries.sorted { lhs, rhs in
            if lhs.category != rhs.category {
                let order: [SystemWallpaperCategory: Int] = [.builtIn: 0, .dynamicOrMore: 1, .solidColors: 2]
                return (order[lhs.category] ?? 9) < (order[rhs.category] ?? 9)
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private static func discoverDownloadedMobileAssets() -> [String: String] {
        let fm = FileManager.default
        let baseURL = URL(fileURLWithPath: mobileAssetsPath)
        var map: [String: String] = [:]
        guard let enumerator = fm.enumerator(
            at: baseURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return map
        }
        for case let fileURL as URL in enumerator {
            let ext = fileURL.pathExtension.lowercased()
            guard WallpaperFileImporter.imageExtensions.contains(ext) else { continue }
            let key = fileURL.deletingPathExtension().lastPathComponent.lowercased()
            if map[key] == nil {
                map[key] = fileURL.standardizedFileURL.path
            }
        }
        return map
    }
}
