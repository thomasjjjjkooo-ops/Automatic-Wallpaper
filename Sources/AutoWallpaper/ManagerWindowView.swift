import AppKit
import AutoWallpaperCore
import SwiftUI
import UniformTypeIdentifiers

enum ManagerTab: String, CaseIterable, Identifiable {
    case rules
    case fallback
    case environment
    case history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rules: return L10n.t("tab.rules")
        case .fallback: return L10n.t("tab.fallback")
        case .environment: return L10n.t("tab.environment")
        case .history: return L10n.t("tab.history")
        }
    }

    var icon: String {
        switch self {
        case .rules: return "slider.horizontal.3"
        case .fallback: return "photo.stack"
        case .environment: return "location.viewfinder"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

struct ManagerWindowView: View {
    @ObservedObject var scheduler: WallpaperScheduler
    @State private var selectedTab: ManagerTab = .rules
    @State private var selectedRuleID: UUID?
    @State private var isDropTargetedFallback = false
    @State private var showingSystemWallpapersForFallback = false
    @State private var showingSimLocationPicker = false
    @State private var simGeocodeStatus: String?
    @State private var isSimGeocoding = false

    private let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm:ss"
        return df
    }()

    var body: some View {
        let _ = scheduler.languageRevision
        VStack(spacing: 0) {
            topNavigationBar
            Divider()

            if scheduler.isExternallyModified {
                externalModificationBanner
                Divider()
            }

            Group {
                switch selectedTab {
                case .rules:
                    rulesWorkspace
                case .fallback:
                    fallbackWorkspace
                case .environment:
                    environmentWorkspace
                case .history:
                    historyWorkspace
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            bottomStatusBar
        }
        .frame(minWidth: 780, idealWidth: 900, minHeight: 540, idealHeight: 620)
        .navigationTitle(L10n.t("app.window.title"))
        .onAppear {
            if selectedRuleID == nil {
                selectedRuleID = scheduler.config.rules.first?.id
            }
        }
    }

    // MARK: - Top Navigation & Action Bar

    private var topNavigationBar: some View {
        HStack(spacing: 12) {
            Picker("", selection: $selectedTab) {
                ForEach(ManagerTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 400)
            .id("tabs-\(scheduler.languageRevision)")

            Spacer(minLength: 10)

            HStack(spacing: 8) {
                Button {
                    scheduler.config.isAutomationEnabled.toggle()
                    scheduler.saveConfig(reevaluate: true)
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(scheduler.config.isAutomationEnabled ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(scheduler.config.isAutomationEnabled ? L10n.t("action.auto.on") : L10n.t("action.auto.off"))
                            .font(.callout)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help(scheduler.config.isAutomationEnabled ? L10n.t("action.auto.pause.help") : L10n.t("action.auto.resume.help"))

                Button {
                    scheduler.switchNextNow()
                } label: {
                    Label(L10n.t("action.next"), systemImage: "forward.fill")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help(L10n.t("action.next.help"))

                Button {
                    scheduler.evaluateAndApply(reason: L10n.t("reason.manualRefresh"))
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help(L10n.t("action.evaluate.help"))
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - External Modification Banner

    private var externalModificationBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.f("banner.externalTitle", scheduler.externalWallpaperFilename))
                    .font(.callout.weight(.medium))
                Text(L10n.t("banner.externalSubtitle"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button(L10n.t("action.resumeRuleWallpaper")) {
                scheduler.resumeFromExternalOverride()
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.small)
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color.orange.opacity(0.11))
    }

    // MARK: - Bottom Status Bar

    private var bottomStatusBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Circle()
                    .fill(
                        scheduler.isExternallyModified
                            ? Color.orange
                            : (scheduler.config.isAutomationEnabled ? Color.green : Color.orange)
                    )
                    .frame(width: 7, height: 7)
                Text(
                    scheduler.isExternallyModified
                        ? L10n.f("footer.externalActive", scheduler.activeRuleName)
                        : L10n.f("footer.active", scheduler.activeRuleName)
                )
                .font(.caption.weight(.medium))
            }

            Divider().frame(height: 12)

            Text(scheduler.statusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            HStack(spacing: 10) {
                Label(scheduler.currentSnapshot.appearance.displayName,
                      systemImage: scheduler.currentSnapshot.appearance == .dark ? "moon.fill" : "sun.max.fill")
                Label(scheduler.currentSnapshot.powerSource.displayName,
                      systemImage: scheduler.currentSnapshot.powerSource == .acPower ? "bolt.fill" : "battery.75")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.bar)
    }

    // MARK: - Tab 1: Rules

    private var rulesWorkspace: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text(L10n.t("rules.priorityHeader"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        addNewRule()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.t("rules.add.help"))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)

                Divider()

                List(selection: $selectedRuleID) {
                    ForEach(Array(scheduler.config.rules.enumerated()), id: \.element.id) { index, rule in
                        ruleRow(rule: rule, index: index)
                            .tag(rule.id)
                    }
                    .onMove { source, destination in
                        scheduler.config.rules.move(fromOffsets: source, toOffset: destination)
                        scheduler.saveConfig(reevaluate: true)
                    }
                }
                .listStyle(.inset)
            }
            .frame(width: 225)

            Divider()

            if let idx = scheduler.config.rules.firstIndex(where: { $0.id == selectedRuleID }) {
                RuleEditorView(
                    scheduler: scheduler,
                    rule: $scheduler.config.rules[idx],
                    onChanged: {
                        scheduler.saveConfig(reevaluate: true)
                    },
                    onDelete: {
                        let deletingID = scheduler.config.rules[idx].id
                        scheduler.config.rules.remove(at: idx)
                        if selectedRuleID == deletingID {
                            selectedRuleID = scheduler.config.rules.first?.id
                        }
                        scheduler.saveConfig(reevaluate: true)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text(L10n.t("rules.emptyPrompt"))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(L10n.t("rules.createNew")) {
                        addNewRule()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func ruleRow(rule: WallpaperRule, index: Int) -> some View {
        let isMatched = scheduler.doesRuleCurrentlyMatch(rule)
        let isActive = scheduler.activeRuleID == rule.id

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("#\(index + 1)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)

                Text(rule.name.isEmpty ? L10n.t("rules.unnamed") : rule.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                    .lineLimit(1)

                Spacer()

                if isActive {
                    Circle().fill(.green).frame(width: 8, height: 8)
                        .help(L10n.t("rules.activeDot.help"))
                } else if isMatched {
                    Circle().fill(.blue.opacity(0.7)).frame(width: 7, height: 7)
                        .help(L10n.t("rules.matchedDot.help"))
                }
            }

            Text(rule.conditions.summary)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            HStack {
                Label(L10n.f("rules.wallpaperCount", rule.wallpapers.count), systemImage: "photo")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if !rule.isEnabled {
                    Text(L10n.t("rules.disabled"))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func addNewRule() {
        let count = scheduler.config.rules.count + 1
        let newRule = WallpaperRule(
            name: L10n.f("rules.newName", count),
            isEnabled: true,
            conditions: RuleConditions(
                matchLogic: .all,
                timeRange: TimeRangeCondition()
            )
        )
        scheduler.config.rules.append(newRule)
        selectedRuleID = newRule.id
        scheduler.saveConfig(reevaluate: false)
    }

    // MARK: - Tab 2: Fallback Wallpapers

    private var fallbackWorkspace: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L10n.t("fallback.desc"))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                GroupBox(L10n.t("fallback.settingsTitle")) {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                        GridRow {
                            Text(L10n.t("editor.playback.order"))
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                            Picker("", selection: Binding(
                                get: { scheduler.config.defaultRotationOrder },
                                set: { scheduler.config.defaultRotationOrder = $0; scheduler.saveConfig() }
                            )) {
                                ForEach(RotationOrder.allCases) { order in
                                    Text(order.displayName).tag(order)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .controlSize(.small)
                            .fixedSize()
                            .id("fb-order-\(scheduler.languageRevision)")
                        }

                        GridRow {
                            Text(L10n.t("editor.playback.scaling"))
                                .foregroundStyle(.secondary)
                            Picker("", selection: Binding(
                                get: { scheduler.config.defaultScaling },
                                set: { scheduler.config.defaultScaling = $0; scheduler.saveConfig() }
                            )) {
                                ForEach(WallpaperScaling.allCases) { scale in
                                    Text(scale.displayName).tag(scale)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 220, alignment: .leading)
                            .id("fb-scale-\(scheduler.languageRevision)")
                        }

                        GridRow {
                            Text(L10n.t("editor.playback.interval"))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                TextField("60", value: Binding(
                                    get: { scheduler.config.defaultRotationIntervalMinutes },
                                    set: { scheduler.config.defaultRotationIntervalMinutes = max(0, $0); scheduler.saveConfig() }
                                ), format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 68)
                                Text(L10n.t("fallback.intervalHint"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox(L10n.f("fallback.listTitle", scheduler.config.defaultWallpapers.count)) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Button {
                                let urls = FilePickerHelper.pickWallpaperURLs()
                                let added = WallpaperFileImporter.importItems(
                                    from: urls,
                                    existing: scheduler.config.defaultWallpapers
                                )
                                if !added.isEmpty {
                                    scheduler.config.defaultWallpapers.append(contentsOf: added)
                                    scheduler.saveConfig()
                                }
                            } label: {
                                Label(L10n.t("action.addLocal"), systemImage: "plus.circle.fill")
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                showingSystemWallpapersForFallback = true
                            } label: {
                                Label(L10n.t("action.addSystem"), systemImage: "macwindow.on.rectangle")
                            }
                            .buttonStyle(.bordered)

                            Spacer()

                            if !scheduler.config.defaultWallpapers.isEmpty {
                                Button(L10n.t("action.clear"), role: .destructive) {
                                    scheduler.config.defaultWallpapers.removeAll()
                                    scheduler.saveConfig()
                                }
                                .controlSize(.small)
                            }
                        }
                        .sheet(isPresented: $showingSystemWallpapersForFallback) {
                            SystemWallpaperPickerSheet(
                                existingPaths: Set(scheduler.config.defaultWallpapers.map(\.path))
                            ) { items in
                                let existingSet = Set(scheduler.config.defaultWallpapers.map(\.path))
                                let unique = items.filter { !existingSet.contains($0.path) }
                                if !unique.isEmpty {
                                    scheduler.config.defaultWallpapers.append(contentsOf: unique)
                                    scheduler.saveConfig()
                                }
                            }
                        }

                        if scheduler.config.defaultWallpapers.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                                Text(L10n.t("fallback.dropHint"))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 150)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(
                                        isDropTargetedFallback ? Color.accentColor : Color.secondary.opacity(0.3),
                                        style: StrokeStyle(lineWidth: 1.5, dash: [6])
                                    )
                            )
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 180), spacing: 12)], spacing: 12) {
                                ForEach(scheduler.config.defaultWallpapers) { item in
                                    VStack(alignment: .leading, spacing: 6) {
                                        WallpaperThumbnailView(path: item.path, maxPixelSize: 320)
                                            .frame(height: 92)
                                            .frame(maxWidth: .infinity)
                                        Text(item.filename)
                                            .font(.caption)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        HStack {
                                            Button(L10n.t("action.apply")) {
                                                scheduler.applyWallpaperManually(
                                                    item,
                                                    scaling: scheduler.config.defaultScaling,
                                                    target: .all,
                                                    label: L10n.t("status.defaultLib")
                                                )
                                            }
                                            .controlSize(.mini)
                                            .buttonStyle(.bordered)
                                            Spacer()
                                            Button(role: .destructive) {
                                                scheduler.config.defaultWallpapers.removeAll { $0.id == item.id }
                                                scheduler.saveConfig()
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(8)
                                    .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                                }
                            }
                        }
                    }
                    .padding(8)
                    .onDrop(of: [.fileURL], isTargeted: $isDropTargetedFallback) { providers in
                        FilePickerHelper.extractDroppedURLs(from: providers) { urls in
                            let added = WallpaperFileImporter.importItems(
                                from: urls,
                                existing: scheduler.config.defaultWallpapers
                            )
                            if !added.isEmpty {
                                scheduler.config.defaultWallpapers.append(contentsOf: added)
                                scheduler.saveConfig()
                            }
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Tab 3: Environment & Settings

    private var environmentWorkspace: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox(L10n.t("env.section.live")) {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                        GridRow {
                            Text(L10n.t("env.time"))
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                            Text(dateFormatter.string(from: scheduler.currentSnapshot.date))
                        }
                        GridRow {
                            Text(L10n.t("env.appearance")).foregroundStyle(.secondary)
                            Text(scheduler.currentSnapshot.appearance.displayName)
                        }
                        GridRow {
                            Text(L10n.t("env.power")).foregroundStyle(.secondary)
                            Text(scheduler.currentSnapshot.powerSource.displayName)
                        }
                        GridRow {
                            Text(L10n.t("env.locationAuth")).foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Text(scheduler.locationAuthState.displayName)
                                Button(L10n.t("env.requestLocation")) {
                                    scheduler.requestLocationAccessAndRefresh()
                                }
                                .controlSize(.small)
                            }
                        }
                        GridRow {
                            Text(L10n.t("env.address")).foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(scheduler.currentSnapshot.addressText ?? L10n.t("env.noAddress"))
                                if let coord = scheduler.currentSnapshot.coordinate {
                                    Text(L10n.f("env.coordsPrefix", coord.formattedString))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if let err = scheduler.locationError {
                                    Text(err)
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox(L10n.t("env.section.sim")) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(L10n.t("env.sim.toggle"), isOn: Binding(
                            get: { scheduler.config.simulatedLocation.isEnabled },
                            set: { enabled in
                                scheduler.config.simulatedLocation.isEnabled = enabled
                                scheduler.saveConfig(reevaluate: true)
                            }
                        ))

                        HStack(spacing: 8) {
                            TextField(L10n.t("env.sim.placeholder"), text: Binding(
                                get: { scheduler.config.simulatedLocation.addressText },
                                set: { text in
                                    scheduler.config.simulatedLocation.addressText = text
                                    scheduler.saveConfig(reevaluate: true)
                                }
                            ))
                            .textFieldStyle(.roundedBorder)

                            Button {
                                geocodeSimulatedAddress()
                            } label: {
                                if isSimGeocoding {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text(L10n.t("env.sim.lookup"))
                                }
                            }
                            .controlSize(.small)
                            .disabled(isSimGeocoding || scheduler.config.simulatedLocation.addressText.trimmingCharacters(in: .whitespaces).isEmpty)

                            Button {
                                showingSimLocationPicker = true
                            } label: {
                                Label(L10n.t("mapPicker.openButton"), systemImage: "map")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .fixedSize()
                        }
                        .sheet(isPresented: $showingSimLocationPicker) {
                            LocationPickerSheet(
                                scheduler: scheduler,
                                initialLabel: scheduler.config.simulatedLocation.addressText,
                                initialAddress: scheduler.config.simulatedLocation.addressText,
                                initialCoordinate: scheduler.config.simulatedLocation.coordinate,
                                showRadiusControl: false
                            ) { result in
                                scheduler.config.simulatedLocation.coordinate = result.coordinate
                                scheduler.config.simulatedLocation.addressText = result.formattedAddress
                                scheduler.config.simulatedLocation.isEnabled = true
                                scheduler.saveConfig(reevaluate: true)
                                simGeocodeStatus = L10n.f("env.sim.updated", result.formattedAddress)
                            }
                        }

                        if let coord = scheduler.config.simulatedLocation.coordinate {
                            Text(L10n.f("env.sim.currentCoords", coord.formattedString))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let simGeocodeStatus {
                            Text(simGeocodeStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                }

                GroupBox(L10n.t("env.section.app")) {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                        GridRow {
                            Text(L10n.t("lang.label"))
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                            HStack(spacing: 10) {
                                Picker("", selection: Binding(
                                    get: { scheduler.config.language },
                                    set: { scheduler.setLanguage($0) }
                                )) {
                                    ForEach(AppLanguage.allCases) { lang in
                                        Text(lang.nativeDisplayName).tag(lang)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 175)
                                .id("lang-picker-\(scheduler.languageRevision)")

                                Text(L10n.t("lang.hint"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        GridRow {
                            Text(L10n.t("env.checkInterval"))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                TextField("30", value: Binding(
                                    get: { scheduler.config.checkIntervalSeconds },
                                    set: { scheduler.config.checkIntervalSeconds = max(5, $0); scheduler.saveConfig(reevaluate: false) }
                                ), format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 64)
                                Text(L10n.t("env.checkIntervalUnit"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        GridRow {
                            Color.clear.frame(width: 1, height: 1)
                            Toggle(L10n.t("env.launchAtLogin"), isOn: Binding(
                                get: { scheduler.config.launchAtLogin },
                                set: { scheduler.setLaunchAtLogin($0) }
                            ))
                        }

                        GridRow {
                            Color.clear.frame(width: 1, height: 1)
                            Button(L10n.t("env.revealConfig")) {
                                let store = ConfigStore()
                                NSWorkspace.shared.activateFileViewerSelecting([store.configURL])
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func geocodeSimulatedAddress() {
        isSimGeocoding = true
        simGeocodeStatus = nil
        let query = scheduler.config.simulatedLocation.addressText
        Task {
            do {
                let result = try await scheduler.geocodeAddress(query)
                scheduler.config.simulatedLocation.coordinate = result.coordinate
                scheduler.config.simulatedLocation.addressText = result.formattedAddress
                scheduler.saveConfig(reevaluate: true)
                simGeocodeStatus = L10n.f("env.sim.updated", result.formattedAddress)
            } catch {
                simGeocodeStatus = L10n.f("editor.loc.geocodeFailed", error.localizedDescription)
            }
            isSimGeocoding = false
        }
    }

    // MARK: - Tab 4: History

    private var historyWorkspace: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L10n.t("history.header"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if !scheduler.history.isEmpty {
                    Button(L10n.t("history.clear"), role: .destructive) {
                        scheduler.clearHistory()
                    }
                    .controlSize(.small)
                }
            }
            .padding(14)

            Divider()

            if scheduler.history.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(L10n.t("history.empty"))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(scheduler.history) { entry in
                    HStack(spacing: 12) {
                        WallpaperThumbnailView(path: entry.wallpaperPath, maxPixelSize: 160)
                            .frame(width: 68, height: 44)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.wallpaperFilename)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            HStack(spacing: 8) {
                                Text(entry.ruleName)
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                                Text(entry.reason)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer()

                        Text(dateFormatter.string(from: entry.timestamp))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }
}
