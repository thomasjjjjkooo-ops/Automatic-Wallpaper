import AppKit
import AutoWallpaperCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 200
        cache.totalCostLimit = 48 * 1024 * 1024
    }

    func thumbnail(for path: String, maxPixelSize: Int = 360) -> NSImage? {
        let resolved = SystemWallpaperCatalog.resolvePreviewPath(for: path)
        let key = "\(resolved)#\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        return nil
    }

    func loadThumbnail(for path: String, maxPixelSize: Int = 360) async -> NSImage? {
        let resolved = SystemWallpaperCatalog.resolvePreviewPath(for: path)
        let key = "\(resolved)#\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let image: NSImage? = await Task.detached(priority: .utility) {
            let url = URL(fileURLWithPath: resolved)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                return nil
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }.value

        if let image {
            cache.setObject(image, forKey: key)
        }
        return image
    }
}

struct WallpaperThumbnailView: View {
    let path: String
    var maxPixelSize: Int = 320
    @State private var image: NSImage?

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(Color.secondary.opacity(0.12))
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .task(id: path) {
                if let cached = ThumbnailCache.shared.thumbnail(for: path, maxPixelSize: maxPixelSize) {
                    self.image = cached
                } else {
                    self.image = await ThumbnailCache.shared.loadThumbnail(for: path, maxPixelSize: maxPixelSize)
                }
            }
    }
}

@MainActor
enum FilePickerHelper {
    static func pickWallpaperURLs() -> [URL] {
        let panel = NSOpenPanel()
        panel.title = L10n.t("filePicker.title")
        panel.prompt = L10n.t("filePicker.prompt")
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [
            .image,
            .folder
        ]
        if panel.runModal() == .OK {
            return panel.urls
        }
        return []
    }

    static func extractDroppedURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        Task { @MainActor in
            var urls: [URL] = []
            for provider in fileProviders {
                if let url = await loadFileURL(from: provider) {
                    urls.append(url)
                }
            }
            completion(urls)
        }
        return true
    }

    private static func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else if let url = item as? URL {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
