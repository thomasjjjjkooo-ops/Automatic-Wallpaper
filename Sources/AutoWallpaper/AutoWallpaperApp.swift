import AppKit
import AutoWallpaperCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let scheduler = WallpaperScheduler()
    private var windowCloseObserver: NSObjectProtocol?
    private var windowKeyObserver: NSObjectProtocol?
    private var isOpeningManagerWindow = false
    private var activationSequenceID = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        syncSystemLanguagePreference()
        applyAppIcon()
        observeWindowLifecycle()
        scheduler.start()

        DispatchQueue.main.async { [weak self] in
            self?.activateManagerWindow()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let windowCloseObserver {
            NotificationCenter.default.removeObserver(windowCloseObserver)
        }
        if let windowKeyObserver {
            NotificationCenter.default.removeObserver(windowKeyObserver)
        }
        scheduler.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running lightly in the menu bar when manager window is closed.
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showInDockIfNeeded()
        focusManagerWindows()
        return true
    }

    func prepareAndActivateManagerWindow(openAction: @escaping @MainActor () -> Void) {
        activationSequenceID += 1
        let sequenceID = activationSequenceID
        isOpeningManagerWindow = true

        // 1. Dismiss the MenuBarExtra popover first so it does not compete for key status
        //    or deactivate the app when closing after the manager window appears.
        dismissMenuBarExtraPopovers()

        // 2. Promote to `.regular` before opening the window so WindowServer treats it
        //    as a standard focusable application window.
        showInDockIfNeeded()

        // 3. Request activation synchronously while still inside the user click event,
        //    then open the SwiftUI Window scene.
        requestAppActivation()
        openAction()

        // 4. Focus the manager window on the next runloop tick.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.activationSequenceID == sequenceID else { return }
            self.focusManagerWindows()
        }

        // 5. Recover if macOS WindowServer got stuck in the classic `.accessory -> .regular`
        //    half-active state (where the window appears grayed out until another app activates).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, self.activationSequenceID == sequenceID else { return }
            if self.isManagerWindowProperlyFocused() {
                self.isOpeningManagerWindow = false
                return
            }
            self.recoverStuckActivation(sequenceID: sequenceID)
        }
    }

    private func activateManagerWindow() {
        activationSequenceID += 1
        let sequenceID = activationSequenceID
        isOpeningManagerWindow = true
        showInDockIfNeeded()
        focusManagerWindows()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, self.activationSequenceID == sequenceID else { return }
            if self.isManagerWindowProperlyFocused() {
                self.isOpeningManagerWindow = false
            } else {
                self.recoverStuckActivation(sequenceID: sequenceID)
            }
        }
    }

    private func requestAppActivation() {
        NSApp.activate()
        NSApp.activate(ignoringOtherApps: true)
    }

    private func focusManagerWindows() {
        showInDockIfNeeded()
        requestAppActivation()
        for window in standardManagerWindows() {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            window.makeMain()
        }
    }

    private func isManagerWindowProperlyFocused() -> Bool {
        guard NSApp.isActive,
              NSWorkspace.shared.frontmostApplication == NSRunningApplication.current else {
            return false
        }
        return standardManagerWindows().contains { $0.isVisible && $0.isKeyWindow && $0.isMainWindow }
    }

    /// Breaks out of the macOS WindowServer bug where calling `setActivationPolicy(.regular)`
    /// while an accessory MenuBarExtra is active leaves the app unable to become key until
    /// another application briefly activates.
    private func recoverStuckActivation(sequenceID: Int) {
        if let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
            dock.activate(options: [])
        } else {
            NSApp.deactivate()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            guard let self, self.activationSequenceID == sequenceID else { return }

            let bundleURL = Bundle.main.bundleURL
            if bundleURL.pathExtension.lowercased() == "app" {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                config.createsNewApplicationInstance = false
                NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { [weak self] _, _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.activationSequenceID == sequenceID else { return }
                        self.focusManagerWindows()
                        self.isOpeningManagerWindow = false
                    }
                }
            }

            self.focusManagerWindows()

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                guard let self, self.activationSequenceID == sequenceID else { return }
                if !self.isManagerWindowProperlyFocused() {
                    self.focusManagerWindows()
                }
                self.isOpeningManagerWindow = false
            }
        }
    }

    private func dismissMenuBarExtraPopovers() {
        for window in NSApp.windows where window.isVisible {
            guard !Self.isStandardAppWindow(window), window.sheetParent == nil else { continue }
            let className = NSStringFromClass(type(of: window))
            // Never close the menu bar status icon itself.
            if className.contains("NSStatusBarWindow") {
                continue
            }
            if className.contains("MenuBarExtra") || className.contains("Popover") || window is NSPanel {
                window.orderOut(nil)
            }
        }
    }

    private func standardManagerWindows() -> [NSWindow] {
        NSApp.windows.filter(Self.isStandardAppWindow)
    }

    private func applyAppIcon() {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = iconImage
        }
    }

    private func syncSystemLanguagePreference() {
        let lang = scheduler.config.language
        if lang == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([lang.rawValue], forKey: "AppleLanguages")
        }
    }

    private func observeWindowLifecycle() {
        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let closingWindow = notification.object as? NSWindow
            Task { @MainActor [weak self] in
                guard let self,
                      let closingWindow,
                      // Crucial: ignore MenuBarExtra popovers, sheets, and panels closing!
                      Self.isStandardAppWindow(closingWindow),
                      !self.isOpeningManagerWindow else {
                    return
                }
                await Task.yield()
                self.updateDockVisibility(excluding: closingWindow)
            }
        }

        windowKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let window = notification.object as? NSWindow
            Task { @MainActor [weak self] in
                guard let window, Self.isStandardAppWindow(window) else { return }
                self?.showInDockIfNeeded()
            }
        }
    }

    func showInDockIfNeeded() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
            applyAppIcon()
        }
    }

    private func updateDockVisibility(excluding closingWindow: NSWindow? = nil) {
        guard !isOpeningManagerWindow else { return }
        let hasVisibleManagerWindow = NSApp.windows.contains { window in
            window !== closingWindow && window.isVisible && Self.isStandardAppWindow(window)
        }
        if hasVisibleManagerWindow {
            showInDockIfNeeded()
        } else if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private static func isStandardAppWindow(_ window: NSWindow) -> Bool {
        guard !(window is NSPanel) else { return false }
        guard window.sheetParent == nil else { return false }
        // Exclude SwiftUI MenuBarExtra status bar windows (their class name contains StatusBar / MenuBarExtra)
        let className = NSStringFromClass(type(of: window))
        if className.contains("StatusBar") || className.contains("MenuBarExtra") || className.contains("Popover") {
            return false
        }
        return window.styleMask.contains(.titled) && window.styleMask.contains(.closable)
    }
}

@main
struct AutoWallpaperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("AutoWallpaper", id: "manager") {
            ManagerWindowView(scheduler: appDelegate.scheduler)
                .navigationTitle(L10n.t("app.window.title"))
        }
        .defaultSize(width: 880, height: 620)
        .windowResizability(.contentMinSize)

        MenuBarExtra("AutoWallpaper", systemImage: "photo.on.rectangle.angled") {
            MenuBarView(
                scheduler: appDelegate.scheduler,
                onOpenManager: { openWindow in
                    appDelegate.prepareAndActivateManagerWindow {
                        openWindow(id: "manager")
                    }
                }
            )
        }
        .menuBarExtraStyle(.window)
    }
}
