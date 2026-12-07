import AppKit
import Combine
import Foundation
import ServiceManagement

@MainActor
public final class WallpaperScheduler: ObservableObject {
    @Published public var config: AppConfig
    @Published public private(set) var history: [SwitchHistoryEntry]
    @Published public private(set) var currentSnapshot: EnvironmentSnapshot
    @Published public private(set) var activeRuleID: UUID?
    @Published public private(set) var activeRuleName: String = L10n.t("status.noRule")
    @Published public private(set) var currentWallpaperPath: String?
    @Published public private(set) var lastSwitchDate: Date?
    @Published public private(set) var statusMessage: String = L10n.t("status.ready")
    @Published public private(set) var locationAuthState: LocationAuthState = .notDetermined
    @Published public private(set) var locationError: String?
    @Published public private(set) var realCoordinate: GeoCoordinate?
    @Published public private(set) var realAddressText: String?

    // External wallpaper modification state (e.g. changed in macOS System Settings)
    @Published public private(set) var isExternallyModified: Bool = false
    @Published public private(set) var externalWallpaperPath: String?
    @Published public private(set) var externalModifiedAt: Date?

    // Bumped on language change to ensure every observing view re-renders immediately
    @Published public private(set) var languageRevision: Int = 0

    private let store: ConfigStore
    private let evaluator = RuleEvaluator()
    private let applier: WallpaperApplying
    private let appearanceMonitor = AppearanceMonitor()
    private let powerMonitor = PowerMonitor()
    private let locationMonitor = LocationMonitor()
    private let externalChangeGraceSeconds: TimeInterval

    private var lastAppliedWallpaperPath: String?
    private var lastAppliedSystemObservedPath: String?
    private var lastAppliedItem: WallpaperItem?
    private var lastAppliedScaling: WallpaperScaling = .fill
    private var lastAppliedTarget: ScreenTarget = .all
    private var lastSpaceSyncDate: Date?
    private var externalOverrideRuleID: UUID?
    private var externalOverrideWasFallback: Bool = false

    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var activeAppObserver: NSObjectProtocol?
    private var isStarted = false

    public init(
        store: ConfigStore = ConfigStore(),
        applier: WallpaperApplying? = nil,
        externalChangeGraceSeconds: TimeInterval = 2.5
    ) {
        self.store = store
        self.applier = applier ?? MacWallpaperApplier()
        self.externalChangeGraceSeconds = externalChangeGraceSeconds
        let loaded = store.loadConfig()
        L10n.currentLanguage = loaded.language
        self.config = loaded
        self.history = store.loadHistory()
        self.activeRuleName = L10n.t("status.noRule")
        self.statusMessage = L10n.t("status.ready")
        self.currentWallpaperPath = self.applier.currentDesktopWallpaperPath()
        self.currentSnapshot = EnvironmentSnapshot(
            date: Date(),
            coordinate: nil,
            addressText: nil,
            appearance: AppearanceMonitor.currentAppearance(),
            powerSource: PowerMonitor.currentPowerSource()
        )
        self.locationAuthState = locationMonitor.authState
        refreshSnapshotLocation()
    }

    public func setLanguage(_ language: AppLanguage) {
        config.language = language
        L10n.currentLanguage = language
        if language == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
        }
        languageRevision += 1
        refreshLocalizedLabels()
        saveConfig(reevaluate: false)
    }

    private func refreshLocalizedLabels() {
        if let activeID = activeRuleID,
           let rule = config.rules.first(where: { $0.id == activeID }) {
            activeRuleName = rule.name
            if isExternallyModified {
                statusMessage = L10n.f("status.externalModified", externalWallpaperFilename)
            } else if !config.isAutomationEnabled {
                statusMessage = L10n.t("status.paused")
            } else {
                statusMessage = L10n.f("status.activeRule", rule.name)
            }
        } else if !config.defaultWallpapers.filter(\.fileExists).isEmpty {
            activeRuleName = L10n.t("status.defaultLib")
            if isExternallyModified {
                statusMessage = L10n.f("status.externalModified", externalWallpaperFilename)
            } else if !config.isAutomationEnabled {
                statusMessage = L10n.t("status.paused")
            } else {
                statusMessage = L10n.t("status.activeFallback")
            }
        } else {
            activeRuleName = L10n.t("status.noRule")
            statusMessage = config.isAutomationEnabled ? L10n.t("status.noWallpapers") : L10n.t("status.paused")
        }
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true

        appearanceMonitor.onChange = { [weak self] mode in
            guard let self else { return }
            self.currentSnapshot.appearance = mode
            self.evaluateAndApply(reason: L10n.f("reason.appearance", mode.displayName))
        }
        appearanceMonitor.start()

        powerMonitor.onChange = { [weak self] power in
            guard let self else { return }
            self.currentSnapshot.powerSource = power
            self.evaluateAndApply(reason: L10n.f("reason.power", power.displayName))
        }
        powerMonitor.start()

        locationMonitor.onUpdate = { [weak self] coord, address, auth, error in
            guard let self else { return }
            self.realCoordinate = coord
            self.realAddressText = address
            self.locationAuthState = auth
            self.locationError = error
            self.refreshSnapshotLocation()
            self.evaluateAndApply(reason: L10n.t("reason.location"))
        }
        if hasLocationCondition {
            locationMonitor.requestPermissionAndStart()
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAndApply(reason: L10n.t("reason.wake"))
            }
        }

        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleActiveSpaceDidChange()
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAndApply(reason: L10n.t("reason.screen"))
            }
        }

        activeAppObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAndApply(reason: L10n.t("reason.appFocus"))
            }
        }

        restartTimer()
        evaluateAndApply(reason: L10n.t("reason.startup"))
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        appearanceMonitor.stop()
        powerMonitor.stop()
        locationMonitor.stop()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
            self.spaceObserver = nil
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        if let activeAppObserver {
            NotificationCenter.default.removeObserver(activeAppObserver)
            self.activeAppObserver = nil
        }
        isStarted = false
    }

    public var hasLocationCondition: Bool {
        config.rules.contains { $0.isEnabled && $0.conditions.location != nil }
    }

    public var externalWallpaperFilename: String {
        guard let path = externalWallpaperPath else { return L10n.t("unknown.wallpaper") }
        return URL(fileURLWithPath: path).lastPathComponent
    }

    public func saveConfig(reevaluate: Bool = true) {
        do {
            try store.saveConfig(config)
        } catch {
            statusMessage = L10n.f("status.saveFailed", error.localizedDescription)
        }
        refreshSnapshotLocation()
        restartTimer()
        if hasLocationCondition && !locationAuthState.isAuthorized && !config.simulatedLocation.isEnabled {
            locationMonitor.requestPermissionAndStart()
        }
        if reevaluate {
            evaluateAndApply(reason: L10n.t("reason.configUpdate"))
        }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        config.launchAtLogin = enabled
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                statusMessage = L10n.f("status.loginItemHint", error.localizedDescription)
            }
        }
        saveConfig(reevaluate: false)
    }

    public func requestLocationAccessAndRefresh() {
        locationMonitor.requestPermissionAndStart()
        locationMonitor.refreshLocation()
    }

    public func geocodeAddress(_ query: String) async throws -> (coordinate: GeoCoordinate, formattedAddress: String) {
        try await locationMonitor.geocodeAddress(query)
    }

    public func availableScreenNames() -> [String] {
        applier.availableScreenNames()
    }

    public func clearHistory() {
        history = []
        try? store.saveHistory(history)
    }

    public func applyWallpaperManually(_ item: WallpaperItem, scaling: WallpaperScaling = .fill, target: ScreenTarget = .all, label: String? = nil) {
        do {
            try applier.apply(wallpaper: item, scaling: scaling, target: target)
            recordAppliedWallpaper(item: item, scaling: scaling, target: target)
            clearExternalOverride()
            statusMessage = L10n.f("status.manualSwitched", item.filename)
            recordHistory(ruleName: label ?? L10n.t("history.manualLabel"), wallpaperPath: item.path, reason: L10n.t("reason.manualApply"))
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    /// Ensures newly entered Mission Control Spaces stay synchronized with the active wallpaper.
    public func handleActiveSpaceDidChange() {
        guard !isExternallyModified else { return }
        guard let item = lastAppliedItem, item.fileExists else { return }

        let observedPaths = applier.currentDesktopWallpaperPaths(for: lastAppliedTarget)
        let allMatch = !observedPaths.isEmpty && observedPaths.allSatisfy { observed in
            Self.pathsMatch(observed, item.path) || Self.pathsMatch(observed, lastAppliedSystemObservedPath)
        }
        guard !allMatch else { return }

        do {
            try applier.applyToActiveSpace(wallpaper: item, scaling: lastAppliedScaling, target: lastAppliedTarget)
            lastAppliedSystemObservedPath = applier.currentDesktopWallpaperPath()
            lastSpaceSyncDate = Date()
        } catch {
            // Keep existing scheduler state untouched if Space sync fails transiently.
        }
    }

    public func switchNextNow() {
        clearExternalOverride()
        evaluateAndApply(reason: L10n.t("reason.manualNext"), forceSwitch: true)
    }

    public func resumeFromExternalOverride() {
        clearExternalOverride()
        evaluateAndApply(reason: L10n.t("reason.resumeExternal"), forceSwitch: true)
    }

    public func evaluateAndApply(reason: String, forceSwitch: Bool = false) {
        currentSnapshot.date = Date()
        currentSnapshot.appearance = AppearanceMonitor.currentAppearance()
        currentSnapshot.powerSource = PowerMonitor.currentPowerSource()
        refreshSnapshotLocation()

        if !forceSwitch {
            detectExternalModificationIfNeeded()
        } else {
            clearExternalOverride()
        }

        guard config.isAutomationEnabled || forceSwitch else {
            if !isExternallyModified {
                statusMessage = L10n.t("status.paused")
            }
            return
        }

        // First look for a matching enabled rule that has existing wallpaper files.
        let matchingRule = config.rules.first { rule in
            evaluator.matches(rule: rule, snapshot: currentSnapshot) && !rule.existingWallpapers.isEmpty
        }

        if let rule = matchingRule {
            let ruleChanged = (activeRuleID != rule.id)
            activeRuleID = rule.id
            activeRuleName = rule.name

            // Strategy 1: Respect external manual modification until a different rule matches.
            if isExternallyModified && !forceSwitch {
                if !ruleChanged && !externalOverrideWasFallback && externalOverrideRuleID == rule.id {
                    statusMessage = L10n.f("status.externalModified", externalWallpaperFilename)
                    return
                } else {
                    clearExternalOverride()
                }
            }

            let wallpapers = rule.existingWallpapers
            let currentInRule = currentWallpaperPath.map { path in
                wallpapers.contains(where: { Self.pathsMatch($0.path, path) })
            } ?? false

            let intervalDue: Bool
            if rule.rotationIntervalMinutes > 0, let lastSwitchDate {
                intervalDue = Date().timeIntervalSince(lastSwitchDate) >= Double(rule.rotationIntervalMinutes * 60)
            } else {
                intervalDue = false
            }

            let displaySettingsChanged = (lastAppliedItem != nil)
                && (lastAppliedScaling != rule.scaling || lastAppliedTarget != rule.screenTarget)
            if !forceSwitch && !ruleChanged && !intervalDue && currentInRule && displaySettingsChanged,
               let currentItem = wallpapers.first(where: { Self.pathsMatch($0.path, currentWallpaperPath) }) {
                applyResolvedWallpaper(
                    currentItem,
                    scaling: rule.scaling,
                    target: rule.screenTarget,
                    ruleName: rule.name,
                    reason: reason
                )
                return
            }

            let shouldSwitch = forceSwitch || ruleChanged || !currentInRule || intervalDue
            guard shouldSwitch else {
                statusMessage = L10n.f("status.activeRule", rule.name)
                return
            }

            if let next = evaluator.selectNextWallpaper(
                from: wallpapers,
                currentPath: currentWallpaperPath,
                order: rule.rotationOrder
            ) {
                applyResolvedWallpaper(
                    next,
                    scaling: rule.scaling,
                    target: rule.screenTarget,
                    ruleName: rule.name,
                    reason: ruleChanged ? L10n.f("reason.ruleMatch", reason) : (intervalDue ? L10n.t("reason.interval") : reason)
                )
            }
            return
        }

        // Fallback to default wallpapers when no rule matches
        let fallbackWallpapers = config.defaultWallpapers.filter(\.fileExists)
        let switchedToFallback = (activeRuleID != nil)
        activeRuleID = nil

        if !fallbackWallpapers.isEmpty {
            activeRuleName = L10n.t("status.defaultLib")

            if isExternallyModified && !forceSwitch {
                if !switchedToFallback && externalOverrideWasFallback {
                    statusMessage = L10n.f("status.externalModified", externalWallpaperFilename)
                    return
                } else {
                    clearExternalOverride()
                }
            }

            let currentInFallback = currentWallpaperPath.map { path in
                fallbackWallpapers.contains(where: { Self.pathsMatch($0.path, path) })
            } ?? false

            let intervalDue: Bool
            if config.defaultRotationIntervalMinutes > 0, let lastSwitchDate {
                intervalDue = Date().timeIntervalSince(lastSwitchDate) >= Double(config.defaultRotationIntervalMinutes * 60)
            } else {
                intervalDue = false
            }

            if forceSwitch || switchedToFallback || !currentInFallback || intervalDue {
                if let next = evaluator.selectNextWallpaper(
                    from: fallbackWallpapers,
                    currentPath: currentWallpaperPath,
                    order: config.defaultRotationOrder
                ) {
                    applyResolvedWallpaper(
                        next,
                        scaling: config.defaultScaling,
                        target: .all,
                        ruleName: L10n.t("status.defaultLib"),
                        reason: intervalDue ? L10n.t("reason.fallbackInterval") : reason
                    )
                }
            } else {
                statusMessage = L10n.t("status.activeFallback")
            }
        } else {
            activeRuleName = L10n.t("status.noRule")
            if !isExternallyModified {
                statusMessage = L10n.t("status.noWallpapers")
            }
        }
    }

    public func doesRuleCurrentlyMatch(_ rule: WallpaperRule) -> Bool {
        evaluator.matches(rule: rule, snapshot: currentSnapshot)
    }

    // MARK: - External Modification Detection

    private func detectExternalModificationIfNeeded() {
        guard let lastApplied = lastAppliedWallpaperPath else { return }
        if externalChangeGraceSeconds > 0 {
            let mostRecentApply = [lastSwitchDate, lastSpaceSyncDate].compactMap { $0 }.max()
            if let mostRecentApply, Date().timeIntervalSince(mostRecentApply) < externalChangeGraceSeconds {
                return
            }
        }

        guard let observed = applier.currentDesktopWallpaperPath(), !observed.isEmpty else {
            return
        }

        let matchesApplied = Self.pathsMatch(observed, lastApplied)
            || Self.pathsMatch(observed, lastAppliedSystemObservedPath)

        if matchesApplied {
            if isExternallyModified {
                clearExternalOverride()
                currentWallpaperPath = lastApplied
            }
            return
        }

        let isNewExternalChange = !isExternallyModified || !Self.pathsMatch(observed, externalWallpaperPath)
        isExternallyModified = true
        currentWallpaperPath = observed

        if isNewExternalChange {
            externalWallpaperPath = observed
            externalModifiedAt = Date()
            externalOverrideRuleID = activeRuleID
            externalOverrideWasFallback = (activeRuleID == nil)
            let name = URL(fileURLWithPath: observed).lastPathComponent
            statusMessage = L10n.f("status.externalModified", name)
            recordHistory(
                ruleName: L10n.t("history.externalRuleName"),
                wallpaperPath: observed,
                reason: L10n.t("reason.externalChange")
            )
        }
    }

    private func recordAppliedWallpaper(item: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) {
        currentWallpaperPath = item.path
        lastAppliedWallpaperPath = item.path
        lastAppliedItem = item
        lastAppliedScaling = scaling
        lastAppliedTarget = target
        lastAppliedSystemObservedPath = applier.currentDesktopWallpaperPath()
        lastSwitchDate = Date()
    }

    private func clearExternalOverride() {
        isExternallyModified = false
        externalWallpaperPath = nil
        externalModifiedAt = nil
        externalOverrideRuleID = nil
        externalOverrideWasFallback = false
    }

    private static func pathsMatch(_ a: String?, _ b: String?) -> Bool {
        WallpaperPathMatcher.pathsMatch(a, b)
    }

    // MARK: - Helpers

    private func applyResolvedWallpaper(
        _ item: WallpaperItem,
        scaling: WallpaperScaling,
        target: ScreenTarget,
        ruleName: String,
        reason: String
    ) {
        do {
            try applier.apply(wallpaper: item, scaling: scaling, target: target)
            recordAppliedWallpaper(item: item, scaling: scaling, target: target)
            clearExternalOverride()
            statusMessage = L10n.f("status.switched", ruleName, item.filename)
            recordHistory(ruleName: ruleName, wallpaperPath: item.path, reason: reason)
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func recordHistory(ruleName: String, wallpaperPath: String, reason: String) {
        let entry = SwitchHistoryEntry(
            timestamp: Date(),
            ruleName: ruleName,
            wallpaperPath: wallpaperPath,
            reason: reason
        )
        history.insert(entry, at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
        try? store.saveHistory(history)
    }

    private func refreshSnapshotLocation() {
        if config.simulatedLocation.isEnabled {
            currentSnapshot.coordinate = config.simulatedLocation.coordinate
            currentSnapshot.addressText = config.simulatedLocation.addressText.isEmpty ? nil : config.simulatedLocation.addressText
        } else {
            currentSnapshot.coordinate = realCoordinate
            currentSnapshot.addressText = realAddressText
        }
    }

    private func restartTimer() {
        timer?.invalidate()
        let interval = TimeInterval(max(5, config.checkIntervalSeconds))
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAndApply(reason: L10n.t("reason.timer"))
            }
        }
    }
}
