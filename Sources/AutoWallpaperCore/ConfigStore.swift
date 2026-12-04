import Foundation

public enum WallpaperFileImporter {
    public static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif", "bmp", "gif"
    ]

    public static let supportedExtensions: Set<String> = imageExtensions.union(["madesktop"])

    public static func isSupportedImage(url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    /// Expands a list of file and/or folder URLs into unique supported WallpaperItems.
    public static func importItems(from urls: [URL], existing: [WallpaperItem] = []) -> [WallpaperItem] {
        var seenPaths = Set(existing.map(\.path))
        var imported: [WallpaperItem] = []
        let fm = FileManager.default

        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }

            if isDir.boolValue {
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) {
                    var dirURLs: [URL] = []
                    for case let fileURL as URL in enumerator {
                        if isSupportedImage(url: fileURL) {
                            dirURLs.append(fileURL)
                        }
                    }
                    dirURLs.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                    for fileURL in dirURLs {
                        let standardized = fileURL.standardizedFileURL.path
                        if seenPaths.insert(standardized).inserted {
                            imported.append(WallpaperItem(path: standardized))
                        }
                    }
                }
            } else if isSupportedImage(url: url) {
                let standardized = url.standardizedFileURL.path
                if seenPaths.insert(standardized).inserted {
                    imported.append(WallpaperItem(path: standardized))
                }
            }
        }
        return imported
    }
}

public final class ConfigStore: Sendable {
    public let configURL: URL
    public let historyURL: URL

    public init(directoryURL: URL? = nil) {
        let baseDir: URL
        if let directoryURL {
            baseDir = directoryURL
        } else {
            let appSupport = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            baseDir = appSupport.appendingPathComponent("AutoWallpaper", isDirectory: true)
        }
        self.configURL = baseDir.appendingPathComponent("config.json")
        self.historyURL = baseDir.appendingPathComponent("history.json")
    }

    public func loadConfig() -> AppConfig {
        guard let data = try? Data(contentsOf: configURL) else {
            return AppConfig()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(AppConfig.self, from: data)) ?? AppConfig()
    }

    public func saveConfig(_ config: AppConfig) throws {
        let dir = configURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(config)
        try data.write(to: configURL, options: [.atomic])
    }

    public func loadHistory() -> [SwitchHistoryEntry] {
        guard let data = try? Data(contentsOf: historyURL) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SwitchHistoryEntry].self, from: data)) ?? []
    }

    public func saveHistory(_ entries: [SwitchHistoryEntry]) throws {
        let dir = historyURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        let trimmed = Array(entries.prefix(100))
        let data = try encoder.encode(trimmed)
        try data.write(to: historyURL, options: [.atomic])
    }
}
