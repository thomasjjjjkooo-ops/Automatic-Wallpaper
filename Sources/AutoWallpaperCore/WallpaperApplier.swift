import AppKit
import CoreGraphics
import Darwin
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

public enum WallpaperPathMatcher {
    public static func pathsMatch(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        let urlA = URL(fileURLWithPath: a).standardizedFileURL
        let urlB = URL(fileURLWithPath: b).standardizedFileURL
        if urlA.path(percentEncoded: false) == urlB.path(percentEncoded: false) {
            return true
        }
        // Handle macOS `.madesktop` resolving to a downloaded MobileAsset image with the same base name
        let extA = urlA.pathExtension.lowercased()
        let extB = urlB.pathExtension.lowercased()
        if extA == "madesktop" || extB == "madesktop" {
            let stemA = urlA.deletingPathExtension().lastPathComponent.lowercased()
            let stemB = urlB.deletingPathExtension().lastPathComponent.lowercased()
            return !stemA.isEmpty && stemA == stemB
        }
        return false
    }
}

public struct WallpaperStoreSyncResult: Sendable {
    public let updatedData: Data
    public let didModify: Bool
    public let foundMatchingDesktop: Bool
}

/// Propagates the freshly applied macOS wallpaper configuration from the active Space
/// to all other Mission Control Spaces in `com.apple.wallpaper/Store/Index.plist`.
public enum WallpaperStoreSync {
    public static var defaultIndexPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
    }

    public static func propagateDesktopToAllSpaces(
        plistData: Data,
        targetDisplayUUIDs: Set<String>,
        applyAllDisplays: Bool,
        expectedWallpaperPath: String
    ) -> WallpaperStoreSyncResult? {
        guard let rawObject = try? PropertyListSerialization.propertyList(
            from: plistData,
            options: [],
            format: nil
        ),
        var root = rawObject as? [String: Any] else {
            return nil
        }

        // 1. Locate the freshly-written authoritative Desktop entry that macOS WallpaperAgent
        //    just generated for `expectedWallpaperPath` (preserving exact Provider, Configuration,
        //    and EncodedOptionValues for static images, HEIC dynamic wallpapers, and .madesktop assets).
        var freshDesktopByDisplay: [String: (date: Date, desktop: [String: Any])] = [:]
        var fallbackFreshDesktop: (date: Date, desktop: [String: Any])?

        func considerCandidate(_ desktop: [String: Any]?, displayUUID: String?) {
            guard let desktop,
                  let path = extractWallpaperPath(from: desktop),
                  WallpaperPathMatcher.pathsMatch(path, expectedWallpaperPath) else {
                return
            }
            let date = (desktop["LastSet"] as? Date) ?? .distantPast
            if let displayUUID {
                if let existing = freshDesktopByDisplay[displayUUID] {
                    if date >= existing.date {
                        freshDesktopByDisplay[displayUUID] = (date, desktop)
                    }
                } else {
                    freshDesktopByDisplay[displayUUID] = (date, desktop)
                }
            }
            if let existingFallback = fallbackFreshDesktop {
                if date >= existingFallback.date {
                    fallbackFreshDesktop = (date, desktop)
                }
            } else {
                fallbackFreshDesktop = (date, desktop)
            }
        }

        if let rootDisplays = root["Displays"] as? [String: Any] {
            for (uuid, value) in rootDisplays {
                if let disp = value as? [String: Any] {
                    considerCandidate(disp["Desktop"] as? [String: Any], displayUUID: uuid)
                }
            }
        }

        if let spaces = root["Spaces"] as? [String: Any] {
            for (_, spaceValue) in spaces {
                guard let space = spaceValue as? [String: Any] else { continue }
                if let spaceDefault = space["Default"] as? [String: Any] {
                    considerCandidate(spaceDefault["Desktop"] as? [String: Any], displayUUID: nil)
                }
                if let spaceDisplays = space["Displays"] as? [String: Any] {
                    for (uuid, dispValue) in spaceDisplays {
                        if let disp = dispValue as? [String: Any] {
                            considerCandidate(disp["Desktop"] as? [String: Any], displayUUID: uuid)
                        }
                    }
                }
            }
        }

        if let systemDefault = root["SystemDefault"] as? [String: Any] {
            considerCandidate(systemDefault["Desktop"] as? [String: Any], displayUUID: nil)
        }

        if let allSpacesAndDisplays = root["AllSpacesAndDisplays"] as? [String: Any] {
            considerCandidate(allSpacesAndDisplays["Desktop"] as? [String: Any], displayUUID: nil)
        }

        guard let fallbackDesktop = fallbackFreshDesktop?.desktop else {
            return WallpaperStoreSyncResult(
                updatedData: plistData,
                didModify: false,
                foundMatchingDesktop: false
            )
        }

        // 2. Propagate to all Spaces for the targeted display(s).
        var didModify = false

        if var spaces = root["Spaces"] as? [String: Any] {
            for (spaceID, spaceValue) in spaces {
                guard var space = spaceValue as? [String: Any] else { continue }
                var spaceChanged = false

                if applyAllDisplays {
                    if var def = space["Default"] as? [String: Any],
                       !desktopContentEquals(def["Desktop"] as? [String: Any], fallbackDesktop) {
                        def["Desktop"] = fallbackDesktop
                        space["Default"] = def
                        spaceChanged = true
                    }

                    if var spaceDisplays = space["Displays"] as? [String: Any] {
                        var displaysChanged = false
                        for (dispUUID, dispValue) in spaceDisplays {
                            guard var disp = dispValue as? [String: Any] else { continue }
                            let targetDesktop = freshDesktopByDisplay[dispUUID]?.desktop ?? fallbackDesktop
                            if !desktopContentEquals(disp["Desktop"] as? [String: Any], targetDesktop) {
                                disp["Desktop"] = targetDesktop
                                spaceDisplays[dispUUID] = disp
                                displaysChanged = true
                            }
                        }
                        if displaysChanged {
                            space["Displays"] = spaceDisplays
                            spaceChanged = true
                        }
                    }
                } else {
                    if var spaceDisplays = space["Displays"] as? [String: Any] {
                        var displaysChanged = false
                        for dispUUID in targetDisplayUUIDs {
                            guard var disp = spaceDisplays[dispUUID] as? [String: Any] else { continue }
                            let targetDesktop = freshDesktopByDisplay[dispUUID]?.desktop ?? fallbackDesktop
                            if !desktopContentEquals(disp["Desktop"] as? [String: Any], targetDesktop) {
                                disp["Desktop"] = targetDesktop
                                spaceDisplays[dispUUID] = disp
                                displaysChanged = true
                            }
                        }
                        if displaysChanged {
                            space["Displays"] = spaceDisplays
                            spaceChanged = true
                        }
                    }
                }

                if spaceChanged {
                    spaces[spaceID] = space
                    didModify = true
                }
            }
            if didModify {
                root["Spaces"] = spaces
            }
        }

        // 3. Keep top-level AllSpacesAndDisplays and Displays consistent when applying to all displays.
        if applyAllDisplays {
            if var allSpaces = root["AllSpacesAndDisplays"] as? [String: Any],
               allSpaces["Desktop"] != nil,
               !desktopContentEquals(allSpaces["Desktop"] as? [String: Any], fallbackDesktop) {
                allSpaces["Desktop"] = fallbackDesktop
                root["AllSpacesAndDisplays"] = allSpaces
                didModify = true
            }

            if var rootDisplays = root["Displays"] as? [String: Any] {
                var displaysChanged = false
                for (dispUUID, dispValue) in rootDisplays {
                    guard var disp = dispValue as? [String: Any], disp["Desktop"] != nil else { continue }
                    let targetDesktop = freshDesktopByDisplay[dispUUID]?.desktop ?? fallbackDesktop
                    if !desktopContentEquals(disp["Desktop"] as? [String: Any], targetDesktop) {
                        disp["Desktop"] = targetDesktop
                        rootDisplays[dispUUID] = disp
                        displaysChanged = true
                    }
                }
                if displaysChanged {
                    root["Displays"] = rootDisplays
                    didModify = true
                }
            }
        }

        guard didModify else {
            return WallpaperStoreSyncResult(
                updatedData: plistData,
                didModify: false,
                foundMatchingDesktop: true
            )
        }

        guard let encoded = try? PropertyListSerialization.data(
            fromPropertyList: root,
            format: .binary,
            options: 0
        ) else {
            return nil
        }

        return WallpaperStoreSyncResult(
            updatedData: encoded,
            didModify: true,
            foundMatchingDesktop: true
        )
    }

    static func extractWallpaperPath(from desktop: [String: Any]) -> String? {
        guard let content = desktop["Content"] as? [String: Any],
              let choices = content["Choices"] as? [[String: Any]],
              let firstChoice = choices.first else {
            return nil
        }

        if let configData = firstChoice["Configuration"] as? Data,
           let configObj = try? PropertyListSerialization.propertyList(from: configData, options: [], format: nil),
           let configDict = configObj as? [String: Any],
           let urlDict = configDict["url"] as? [String: Any],
           let relative = urlDict["relative"] as? String,
           let url = URL(string: relative) {
            return url.path(percentEncoded: false)
        }

        if let files = firstChoice["Files"] as? [[String: Any]],
           let firstFile = files.first,
           let relative = firstFile["relative"] as? String,
           let url = URL(string: relative) {
            return url.path(percentEncoded: false)
        }

        return nil
    }

    private static func desktopContentEquals(_ lhs: [String: Any]?, _ rhs: [String: Any]) -> Bool {
        guard let lhsContent = lhs?["Content"] as? NSDictionary,
              let rhsContent = rhs["Content"] as? NSDictionary else {
            return false
        }
        return lhsContent.isEqual(to: rhsContent as? [AnyHashable: Any] ?? [:])
    }
}

@MainActor
public protocol WallpaperApplying {
    func apply(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws
    func applyToActiveSpace(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws
    func currentDesktopWallpaperPath() -> String?
    func currentDesktopWallpaperPaths(for target: ScreenTarget) -> [String]
    func availableScreenNames() -> [String]
}

public extension WallpaperApplying {
    func applyToActiveSpace(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws {
        try apply(wallpaper: wallpaper, scaling: scaling, target: target)
    }

    func currentDesktopWallpaperPaths(for target: ScreenTarget) -> [String] {
        currentDesktopWallpaperPath().map { [$0] } ?? []
    }
}

@MainActor
public final class MacWallpaperApplier: WallpaperApplying {
    private var storeSyncTask: Task<Void, Never>?

    public init() {}

    public func apply(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws {
        try applyToActiveSpace(wallpaper: wallpaper, scaling: scaling, target: target)

        let screens = resolveScreens(for: target)
        let targetDisplayUUIDs = Set(screens.compactMap(Self.displayUUID(for:)))
        scheduleAllSpacesStoreSync(
            expectedWallpaperPath: wallpaper.path,
            targetDisplayUUIDs: targetDisplayUUIDs,
            applyAllDisplays: target == .all
        )
    }

    public func applyToActiveSpace(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws {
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
        return NSWorkspace.shared.desktopImageURL(for: screen)?.path(percentEncoded: false)
    }

    public func currentDesktopWallpaperPaths(for target: ScreenTarget) -> [String] {
        resolveScreens(for: target).compactMap { screen in
            NSWorkspace.shared.desktopImageURL(for: screen)?.path(percentEncoded: false)
        }
    }

    public func availableScreenNames() -> [String] {
        NSScreen.screens.map(\.localizedName)
    }

    private func scheduleAllSpacesStoreSync(
        expectedWallpaperPath: String,
        targetDisplayUUIDs: Set<String>,
        applyAllDisplays: Bool
    ) {
        storeSyncTask?.cancel()
        let indexURL = WallpaperStoreSync.defaultIndexPlistURL

        storeSyncTask = Task {
            let retryDelaysMs: [UInt64] = [180, 300, 500, 800]
            for delayMs in retryDelaysMs {
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
                if Task.isCancelled { return }

                guard let data = try? Data(contentsOf: indexURL),
                      let result = WallpaperStoreSync.propagateDesktopToAllSpaces(
                          plistData: data,
                          targetDisplayUUIDs: targetDisplayUUIDs,
                          applyAllDisplays: applyAllDisplays,
                          expectedWallpaperPath: expectedWallpaperPath
                      ) else {
                    return
                }

                guard result.foundMatchingDesktop else {
                    // WallpaperAgent has not flushed the new Desktop entry to Index.plist yet; retry shortly.
                    continue
                }

                if result.didModify {
                    do {
                        try result.updatedData.write(to: indexURL, options: .atomic)
                        Self.reloadWallpaperAgent()
                    } catch {
                        // Fall back cleanly to activeSpaceDidChangeNotification sync in WallpaperScheduler.
                    }
                }
                return
            }
        }
    }

    private static func reloadWallpaperAgent() {
        let agents = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.wallpaper.agent")
        for agent in agents {
            let pid = agent.processIdentifier
            if pid > 0 {
                Darwin.kill(pid, SIGTERM)
            }
        }
    }

    private static func displayUUID(for screen: NSScreen) -> String? {
        guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        let displayID = CGDirectDisplayID(screenNumber.uint32Value)
        guard let cfUUID = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return nil
        }
        return CFUUIDCreateString(nil, cfUUID) as String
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
