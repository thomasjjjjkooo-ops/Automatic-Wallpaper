import AppKit
import AutoWallpaperCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let scheduler = WallpaperScheduler()
    private var windowCloseObserver: NSObjectProtocol?
    private var windowKeyObserver: NSObjectProtocol?
    private var isOpeningManagerWindow = false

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

    func prepareAndActivateManagerWindow(openAction: @escaping @MainActor () -> Void) {
        isOpeningManagerWindow = true
        showInDockIfNeeded()
        openAction()

        // Activate cleanly after MenuBarExtra finishes dismissing and WindowServer applies `.regular` policy.
        let activate: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            self.showInDockIfNeeded()
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApp.activate(ignoringOtherApps: true)
            for window in NSApp.windows where Self.isStandardAppWindow(window) {
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
            }
        }

        DispatchQueue.main.async {
            activate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            activate()
            self?.isOpeningManagerWindow = false
        }
    }

    private func activateManagerWindow() {
        showInDockIfNeeded()
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where Self.isStandardAppWindow(window) {
            window.makeKeyAndOrderFront(nil)
        }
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
