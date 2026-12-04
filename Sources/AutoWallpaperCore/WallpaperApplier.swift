import AppKit
import Foundation

public enum WallpaperApplyError: LocalizedError, Sendable {
    case fileNotFound(String)
    case noTargetScreens
    case applyFailed(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            return L10n.f("applyErr.notFound", path)
        case .noTargetScreens:
            return L10n.t("applyErr.noScreen")
        case .applyFailed(let reason):
            return L10n.f("applyErr.failed", reason)
        }
    }
}

@MainActor
public protocol WallpaperApplying {
    func apply(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws
    func currentDesktopWallpaperPath() -> String?
    func availableScreenNames() -> [String]
}

@MainActor
public final class MacWallpaperApplier: WallpaperApplying {
    public init() {}

    public func apply(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws {
        guard FileManager.default.fileExists(atPath: wallpaper.path) else {
            throw WallpaperApplyError.fileNotFound(wallpaper.path)
        }

        let screens = resolveScreens(for: target)
        guard !screens.isEmpty else {
            throw WallpaperApplyError.noTargetScreens
        }

        let options = desktopImageOptions(for: scaling)
        let workspace = NSWorkspace.shared

        for screen in screens {
            do {
                try workspace.setDesktopImageURL(wallpaper.url, for: screen, options: options)
            } catch {
                throw WallpaperApplyError.applyFailed(error.localizedDescription)
            }
        }
    }

    public func currentDesktopWallpaperPath() -> String? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            return nil
        }
        return NSWorkspace.shared.desktopImageURL(for: screen)?.path
    }

    public func availableScreenNames() -> [String] {
        NSScreen.screens.map(\.localizedName)
    }

    private func resolveScreens(for target: ScreenTarget) -> [NSScreen] {
        switch target {
        case .all:
            return NSScreen.screens
        case .main:
            if let main = NSScreen.main ?? NSScreen.screens.first {
                return [main]
            }
            return []
        case .specific(let name):
            let matched = NSScreen.screens.filter { $0.localizedName == name }
            if !matched.isEmpty {
                return matched
            }
            return NSScreen.screens
        }
    }

    private func desktopImageOptions(for scaling: WallpaperScaling) -> [NSWorkspace.DesktopImageOptionKey: Any] {
        switch scaling {
        case .fill:
            return [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: true
            ]
        case .fit:
            return [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: false
            ]
        case .stretch:
            return [
                .imageScaling: NSImageScaling.scaleAxesIndependently.rawValue,
                .allowClipping: true
            ]
        case .center:
            return [
                .imageScaling: NSImageScaling.scaleNone.rawValue,
                .allowClipping: false
            ]
        }
    }
}
