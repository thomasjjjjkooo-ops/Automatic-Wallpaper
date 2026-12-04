import AutoWallpaperCore
import SwiftUI
import UniformTypeIdentifiers

struct RuleEditorView: View {
    @ObservedObject var scheduler: WallpaperScheduler
    @Binding var rule: WallpaperRule
    let onChanged: () -> Void
    let onDelete: () -> Void

    @State private var addressSearchQuery: String = ""
    @State private var geocodeStatus: String?
    @State private var isGeocoding: Bool = false
    @State private var isTargetedForDrop: Bool = false
    @State private var showingSystemWallpapers: Bool = false
    @State private var showingLocationPicker: Bool = false

    private let columns = [
        GridItem(.adaptive(minimum: 130, maximum: 170), spacing: 12)
    ]

    var body: some View {
        let _ = scheduler.languageRevision
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                conditionsSection
                playbackSection
                wallpapersSection
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                TextField(L10n.t("editor.ruleNamePlaceholder"), text: Binding(
                    get: { rule.name },
                    set: { rule.name = $0; onChanged() }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.title3.weight(.semibold))
                .frame(minWidth: 120, maxWidth: .infinity)

                Toggle(L10n.t("editor.enabled"), isOn: Binding(
                    get: { rule.isEnabled },
                    set: { rule.isEnabled = $0; onChanged() }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .fixedSize()

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L10n.t("action.deleteRule.help"))
            }

            HStack(spacing: 8) {
                if scheduler.doesRuleCurrentlyMatch(rule) {
                    Label(L10n.t("editor.matchedBadge"), systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.12), in: Capsule())
                        .fixedSize()
                } else {
                    Label(rule.isEnabled ? L10n.t("editor.unmatchedBadge") : L10n.t("editor.disabledBadge"), systemImage: "circle.dashed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.1), in: Capsule())
                        .fixedSize()
                }

                Text(rule.conditions.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    // MARK: - Conditions

    private var conditionsSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Text(L10n.t("editor.matchLogic"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    matchLogicPicker
                }

                Divider()

                timeConditionBlock

                Divider()

                locationConditionBlock

                Divider()

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) {
                        appearanceConditionBlock
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Divider().frame(height: 52)
                        powerConditionBlock
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        appearanceConditionBlock
                        Divider()
                        powerConditionBlock
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(L10n.t("editor.section.conditions"), systemImage: "checklist")
                .font(.headline)
        }
    }

    private var matchLogicPicker: some View {
        Picker("", selection: Binding(
            get: { rule.conditions.matchLogic },
            set: { rule.conditions.matchLogic = $0; onChanged() }
        )) {
            ForEach(ConditionMatchLogic.allCases) { logic in
                Text(logic.displayName).tag(logic)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .controlSize(.small)
        .fixedSize()
        .id("logic-\(scheduler.languageRevision)")
    }

    private var timeConditionBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Toggle(isOn: Binding(
                    get: { rule.conditions.timeRange != nil },
                    set: { enabled in
                        rule.conditions.timeRange = enabled ? TimeRangeCondition() : nil
                        onChanged()
                    }
                )) {
                    Label(L10n.t("editor.cond.time"), systemImage: "clock")
                        .font(.subheadline.weight(.medium))
                }

                Spacer(minLength: 8)

                if let timeRange = rule.conditions.timeRange {
                    Picker("", selection: Binding(
                        get: { timeRange.isNegated },
                        set: { negated in
                            var updated = timeRange
                            updated.isNegated = negated
                            rule.conditions.timeRange = updated
                            onChanged()
                        }
                    )) {
                        Text(L10n.t("negate.time.inside")).tag(false)
                        Text(L10n.t("negate.time.outside")).tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()
                    .id("time-neg-\(scheduler.languageRevision)")
                }
            }

            if let timeRange = rule.conditions.timeRange {
                VStack(alignment: .leading, spacing: 10) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            timePickersPair(timeRange: timeRange)
                            if timeRange.start > timeRange.end {
                                overnightBadge
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            timePickersPair(timeRange: timeRange)
                            if timeRange.start > timeRange.end {
                                overnightBadge
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        weekdayButtonsRow(timeRange: timeRange)
                        HStack(spacing: 10) {
                            Text(L10n.t("editor.time.quickPreset"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            weekdayPresetButtons(timeRange: timeRange)
                        }
                    }
                }
                .padding(.leading, 22)
            }
        }
    }

    private func timePickersPair(timeRange: TimeRangeCondition) -> some View {
        HStack(spacing: 8) {
            Text(L10n.t("editor.time.start"))
                .font(.callout)
                .foregroundStyle(.secondary)
            DatePicker(
                "",
                selection: Binding(
                    get: { timeRange.start.toDate() },
                    set: { newDate in
                        var updated = timeRange
                        updated.start = TimeOfDay.from(date: newDate)
                        rule.conditions.timeRange = updated
                        onChanged()
                    }
                ),
                displayedComponents: .hourAndMinute
            )
            .labelsHidden()
            .fixedSize()

            Text(L10n.t("editor.time.to"))
                .font(.callout)
                .foregroundStyle(.secondary)

            Text(L10n.t("editor.time.end"))
                .font(.callout)
                .foregroundStyle(.secondary)
            DatePicker(
                "",
                selection: Binding(
                    get: { timeRange.end.toDate() },
                    set: { newDate in
                        var updated = timeRange
                        updated.end = TimeOfDay.from(date: newDate)
                        rule.conditions.timeRange = updated
                        onChanged()
                    }
                ),
                displayedComponents: .hourAndMinute
            )
            .labelsHidden()
            .fixedSize()
        }
    }

    private var overnightBadge: some View {
        Text(L10n.t("editor.time.overnight"))
            .font(.caption)
            .foregroundStyle(.orange)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.orange.opacity(0.12), in: Capsule())
            .fixedSize()
    }

    private func weekdayButtonsRow(timeRange: TimeRangeCondition) -> some View {
        HStack(spacing: 4) {
            Text(L10n.t("editor.time.repeat"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()

            let orderedDays = [2, 3, 4, 5, 6, 7, 1]
            ForEach(orderedDays, id: \.self) { dayNum in
                let selected = timeRange.weekdays.isEmpty || timeRange.weekdays.contains(dayNum)
                Button(L10n.t("day.\(dayNum)")) {
                    var updated = timeRange
                    if updated.weekdays.isEmpty {
                        updated.weekdays = Set([1, 2, 3, 4, 5, 6, 7])
                    }
                    if updated.weekdays.contains(dayNum) {
                        updated.weekdays.remove(dayNum)
                    } else {
                        updated.weekdays.insert(dayNum)
                    }
                    if updated.weekdays.count == 7 {
                        updated.weekdays = []
                    }
                    rule.conditions.timeRange = updated
                    onChanged()
                }
                .buttonStyle(.bordered)
                .tint(selected ? .accentColor : .secondary)
                .controlSize(.small)
                .fixedSize()
            }
        }
    }

    private func weekdayPresetButtons(timeRange: TimeRangeCondition) -> some View {
        HStack(spacing: 10) {
            Button(L10n.t("editor.preset.daily")) {
                var updated = timeRange
                updated.weekdays = []
                rule.conditions.timeRange = updated
                onChanged()
            }
            .controlSize(.small)
            .buttonStyle(.link)

            Button(L10n.t("editor.preset.weekdays")) {
                var updated = timeRange
                updated.weekdays = [2, 3, 4, 5, 6]
                rule.conditions.timeRange = updated
                onChanged()
            }
            .controlSize(.small)
            .buttonStyle(.link)

            Button(L10n.t("editor.preset.weekends")) {
                var updated = timeRange
                updated.weekdays = [1, 7]
                rule.conditions.timeRange = updated
                onChanged()
            }
            .controlSize(.small)
            .buttonStyle(.link)
        }
        .fixedSize()
    }

    private var locationConditionBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Toggle(isOn: Binding(
                    get: { rule.conditions.location != nil },
                    set: { enabled in
                        rule.conditions.location = enabled ? LocationCondition() : nil
                        onChanged()
                    }
                )) {
                    Label(L10n.t("editor.cond.location"), systemImage: "mappin.and.ellipse")
                        .font(.subheadline.weight(.medium))
                }

                Spacer(minLength: 8)

                if let loc = rule.conditions.location {
                    Picker("", selection: Binding(
                        get: { loc.isNegated },
                        set: { negated in
                            var updated = loc
                            updated.isNegated = negated
                            rule.conditions.location = updated
                            onChanged()
                        }
                    )) {
                        Text(loc.matchMode == .radius ? L10n.t("negate.loc.inside") : L10n.t("negate.loc.contains")).tag(false)
                        Text(loc.matchMode == .radius ? L10n.t("negate.loc.outside") : L10n.t("negate.loc.excludes")).tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()
                    .id("loc-neg-\(loc.matchMode.rawValue)-\(scheduler.languageRevision)")
                }
            }

            if let loc = rule.conditions.location {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Picker("", selection: Binding(
                            get: { loc.matchMode },
                            set: { mode in
                                var updated = loc
                                updated.matchMode = mode
                                rule.conditions.location = updated
                                onChanged()
                            }
                        )) {
                            ForEach(LocationMatchMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .controlSize(.small)
                        .fixedSize()
                        .id("loc-mode-\(scheduler.languageRevision)")

                        Spacer(minLength: 8)

                        Button {
                            showingLocationPicker = true
                        } label: {
                            Label(L10n.t("mapPicker.openButton"), systemImage: "map")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .fixedSize()
                    }
                    .sheet(isPresented: $showingLocationPicker) {
                        LocationPickerSheet(
                            scheduler: scheduler,
                            initialLabel: loc.label,
                            initialAddress: loc.addressKeyword,
                            initialCoordinate: loc.coordinate,
                            initialRadiusMeters: loc.radiusMeters,
                            showRadiusControl: loc.matchMode == .radius,
                            isNegated: loc.isNegated
                        ) { result in
                            var updated = loc
                            updated.coordinate = result.coordinate
                            if loc.matchMode == .radius {
                                updated.label = result.label
                                updated.radiusMeters = result.radiusMeters
                                geocodeStatus = L10n.f("editor.loc.geocodeSuccess", result.formattedAddress, result.coordinate.formattedString)
                            } else {
                                updated.addressKeyword = result.label
                            }
                            rule.conditions.location = updated
                            onChanged()
                        }
                    }

                    if loc.matchMode == .addressKeyword {
                        HStack(spacing: 8) {
                            TextField(L10n.t("editor.loc.keywordPlaceholder"), text: Binding(
                                get: { loc.addressKeyword },
                                set: { text in
                                    var updated = loc
                                    updated.addressKeyword = text
                                    rule.conditions.location = updated
                                    onChanged()
                                }
                            ))
                            .textFieldStyle(.roundedBorder)

                            if let currentAddr = scheduler.currentSnapshot.addressText, !currentAddr.isEmpty {
                                Button(L10n.t("editor.loc.fillCurrent")) {
                                    var updated = loc
                                    updated.addressKeyword = currentAddr
                                    rule.conditions.location = updated
                                    onChanged()
                                }
                                .controlSize(.small)
                                .fixedSize()
                            }
                        }
                    } else {
                        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                            GridRow {
                                Text(L10n.t("editor.loc.placeName"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField(L10n.t("editor.loc.placeNamePlaceholder"), text: Binding(
                                    get: { loc.label },
                                    set: { text in
                                        var updated = loc
                                        updated.label = text
                                        rule.conditions.location = updated
                                        onChanged()
                                    }
                                ))
                                .textFieldStyle(.roundedBorder)
                            }

                            GridRow {
                                Text(L10n.t("editor.loc.addressGeocode"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 6) {
                                    TextField(L10n.t("editor.loc.searchPlaceholder"), text: $addressSearchQuery)
                                        .textFieldStyle(.roundedBorder)

                                    Button {
                                        geocodeLocation(loc)
                                    } label: {
                                        if isGeocoding {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Text(L10n.t("editor.loc.parse"))
                                        }
                                    }
                                    .controlSize(.small)
                                    .disabled(isGeocoding || addressSearchQuery.trimmingCharacters(in: .whitespaces).isEmpty)

                                    Button(L10n.t("editor.loc.currentPos")) {
                                        if let current = scheduler.currentSnapshot.coordinate {
                                            var updated = loc
                                            updated.coordinate = current
                                            if updated.label.isEmpty || updated.label == L10n.t("loc.defaultLabel") {
                                                updated.label = scheduler.currentSnapshot.addressText ?? L10n.t("editor.loc.currentPos")
                                            }
                                            rule.conditions.location = updated
                                            geocodeStatus = L10n.f("editor.loc.usedCurrentCoord", current.formattedString)
                                            onChanged()
                                        } else {
                                            scheduler.requestLocationAccessAndRefresh()
                                            geocodeStatus = L10n.t("editor.loc.fetchingCurrent")
                                        }
                                    }
                                    .controlSize(.small)
                                    .fixedSize()
                                }
                            }

                            GridRow {
                                Text(L10n.t("editor.loc.coords"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 8) {
                                    Text(L10n.t("editor.loc.lat")).font(.caption).foregroundStyle(.secondary)
                                    TextField("31.2304", value: Binding(
                                        get: { loc.coordinate?.latitude ?? 0 },
                                        set: { lat in
                                            var updated = loc
                                            let lng = updated.coordinate?.longitude ?? 0
                                            updated.coordinate = GeoCoordinate(latitude: lat, longitude: lng)
                                            rule.conditions.location = updated
                                            onChanged()
                                        }
                                    ), format: .number.precision(.fractionLength(0...6)))
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 110)

                                    Text(L10n.t("editor.loc.lng")).font(.caption).foregroundStyle(.secondary)
                                    TextField("121.4737", value: Binding(
                                        get: { loc.coordinate?.longitude ?? 0 },
                                        set: { lng in
                                            var updated = loc
                                            let lat = updated.coordinate?.latitude ?? 0
                                            updated.coordinate = GeoCoordinate(latitude: lat, longitude: lng)
                                            rule.conditions.location = updated
                                            onChanged()
                                        }
                                    ), format: .number.precision(.fractionLength(0...6)))
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 110)
                                }
                            }

                            GridRow {
                                Text(L10n.t("editor.loc.radius"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 8) {
                                    TextField("1000", value: Binding(
                                        get: { Int(loc.radiusMeters) },
                                        set: { val in
                                            var updated = loc
                                            updated.radiusMeters = Double(max(50, val))
                                            rule.conditions.location = updated
                                            onChanged()
                                        }
                                    ), format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 80)

                                    Text(L10n.t("editor.loc.meters"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)

                                    Menu(L10n.t("editor.time.quickPreset")) {
                                        ForEach([200, 500, 1000, 3000, 10000], id: \.self) { meters in
                                            Button(meters >= 1000 ? "\(meters / 1000) km" : "\(meters) m") {
                                                var updated = loc
                                                updated.radiusMeters = Double(meters)
                                                rule.conditions.location = updated
                                                onChanged()
                                            }
                                        }
                                    }
                                    .controlSize(.small)
                                    .fixedSize()
                                }
                            }
                        }

                        if let geocodeStatus {
                            Text(geocodeStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.leading, 22)
            }
        }
    }

    private var appearanceConditionBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { rule.conditions.appearance != nil },
                set: { enabled in
                    rule.conditions.appearance = enabled ? .dark : nil
                    onChanged()
                }
            )) {
                Label(L10n.t("editor.cond.appearance"), systemImage: "circle.lefthalf.filled")
                    .font(.subheadline.weight(.medium))
            }

            if let mode = rule.conditions.appearance {
                Picker("", selection: Binding(
                    get: { mode },
                    set: { rule.conditions.appearance = $0; onChanged() }
                )) {
                    ForEach(AppearanceMode.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .padding(.leading, 22)
                .id("app-mode-\(scheduler.languageRevision)")
            }
        }
    }

    private var powerConditionBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { rule.conditions.powerSource != nil },
                set: { enabled in
                    rule.conditions.powerSource = enabled ? .acPower : nil
                    onChanged()
                }
            )) {
                Label(L10n.t("editor.cond.power"), systemImage: "bolt.batteryblock")
                    .font(.subheadline.weight(.medium))
            }

            if let power = rule.conditions.powerSource {
                Picker("", selection: Binding(
                    get: { power },
                    set: { rule.conditions.powerSource = $0; onChanged() }
                )) {
                    ForEach(PowerSource.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .padding(.leading, 22)
                .id("pow-mode-\(scheduler.languageRevision)")
            }
        }
    }

    // MARK: - Playback & Display Options

    private var playbackSection: some View {
        GroupBox {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    Text(L10n.t("editor.playback.order"))
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                    Picker("", selection: Binding(
                        get: { rule.rotationOrder },
                        set: { rule.rotationOrder = $0; onChanged() }
                    )) {
                        ForEach(RotationOrder.allCases) { order in
                            Text(order.displayName).tag(order)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()
                    .id("rot-order-\(scheduler.languageRevision)")
                }

                GridRow {
                    Text(L10n.t("editor.playback.interval"))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        TextField("30", value: Binding(
                            get: { rule.rotationIntervalMinutes },
                            set: { rule.rotationIntervalMinutes = max(0, $0); onChanged() }
                        ), format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 68)
                        Text(L10n.t("editor.playback.intervalHint"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                GridRow {
                    Text(L10n.t("editor.playback.scaling"))
                        .foregroundStyle(.secondary)
                    Picker("", selection: Binding(
                        get: { rule.scaling },
                        set: { rule.scaling = $0; onChanged() }
                    )) {
                        ForEach(WallpaperScaling.allCases) { scale in
                            Text(scale.displayName).tag(scale)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220, alignment: .leading)
                    .id("rot-scale-\(scheduler.languageRevision)")
                }

                GridRow {
                    Text(L10n.t("editor.playback.screen"))
                        .foregroundStyle(.secondary)
                    Picker("", selection: Binding(
                        get: { rule.screenTarget },
                        set: { rule.screenTarget = $0; onChanged() }
                    )) {
                        Text(L10n.t("screen.all")).tag(ScreenTarget.all)
                        Text(L10n.t("screen.main")).tag(ScreenTarget.main)
                        ForEach(scheduler.availableScreenNames(), id: \.self) { name in
                            Text(L10n.f("screen.specific", name)).tag(ScreenTarget.specific(name))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240, alignment: .leading)
                    .id("rot-screen-\(scheduler.languageRevision)")
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(L10n.t("editor.section.playback"), systemImage: "display")
                .font(.headline)
        }
    }

    // MARK: - Wallpapers Grid

    private var wallpapersSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button {
                        let urls = FilePickerHelper.pickWallpaperURLs()
                        addWallpapers(from: urls)
                    } label: {
                        Label(L10n.t("action.addLocal"), systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)

                    Button {
                        showingSystemWallpapers = true
                    } label: {
                        Label(L10n.t("action.addSystem"), systemImage: "macwindow.on.rectangle")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                    Text(L10n.f("editor.wallpapers.selectedCount", rule.wallpapers.count))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    if !rule.wallpapers.isEmpty {
                        Button(L10n.t("action.clear"), role: .destructive) {
                            rule.wallpapers.removeAll()
                            onChanged()
                        }
                        .controlSize(.small)
                    }
                }
                .sheet(isPresented: $showingSystemWallpapers) {
                    SystemWallpaperPickerSheet(
                        existingPaths: Set(rule.wallpapers.map(\.path))
                    ) { items in
                        let existingSet = Set(rule.wallpapers.map(\.path))
                        let unique = items.filter { !existingSet.contains($0.path) }
                        guard !unique.isEmpty else { return }
                        rule.wallpapers.append(contentsOf: unique)
                        onChanged()
                    }
                }

                if rule.wallpapers.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.stack")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(L10n.t("editor.wallpapers.dropHint"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 130)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(
                                isTargetedForDrop ? Color.accentColor : Color.secondary.opacity(0.3),
                                style: StrokeStyle(lineWidth: 1.5, dash: [6])
                            )
                    )
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(rule.wallpapers) { item in
                            wallpaperCard(item)
                        }
                    }
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(isTargetedForDrop ? Color.accentColor : Color.clear, lineWidth: 2)
                    )
                }
            }
            .padding(8)
            .onDrop(of: [.fileURL], isTargeted: $isTargetedForDrop) { providers in
                FilePickerHelper.extractDroppedURLs(from: providers) { urls in
                    addWallpapers(from: urls)
                }
            }
        } label: {
            Label(L10n.t("editor.section.wallpapers"), systemImage: "photo.on.rectangle")
                .font(.headline)
        }
    }

    private func wallpaperCard(_ item: WallpaperItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                WallpaperThumbnailView(path: item.path, maxPixelSize: 320)
                    .frame(height: 88)
                    .frame(maxWidth: .infinity)

                if scheduler.currentWallpaperPath == item.path {
                    Text(L10n.t("editor.badge.current"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor, in: Capsule())
                        .padding(5)
                } else if !item.fileExists {
                    Text(L10n.t("editor.badge.missing"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.red, in: Capsule())
                        .padding(5)
                }
            }

            Text(item.filename)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)

            HStack(spacing: 6) {
                Button(L10n.t("action.apply")) {
                    scheduler.applyWallpaperManually(
                        item,
                        scaling: rule.scaling,
                        target: rule.screenTarget,
                        label: rule.name
                    )
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .disabled(!item.fileExists)

                Spacer()

                Button(role: .destructive) {
                    rule.wallpapers.removeAll { $0.id == item.id }
                    onChanged()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.t("action.removeFromList.help"))
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private func addWallpapers(from urls: [URL]) {
        let added = WallpaperFileImporter.importItems(from: urls, existing: rule.wallpapers)
        guard !added.isEmpty else { return }
        rule.wallpapers.append(contentsOf: added)
        onChanged()
    }

    private func geocodeLocation(_ loc: LocationCondition) {
        isGeocoding = true
        geocodeStatus = nil
        let query = addressSearchQuery
        Task {
            do {
                let result = try await scheduler.geocodeAddress(query)
                var updated = loc
                updated.coordinate = result.coordinate
                if updated.label.isEmpty || updated.label == L10n.t("loc.defaultLabel") {
                    updated.label = query
                }
                rule.conditions.location = updated
                geocodeStatus = L10n.f("editor.loc.geocodeSuccess", result.formattedAddress, result.coordinate.formattedString)
                onChanged()
            } catch {
                geocodeStatus = L10n.f("editor.loc.geocodeFailed", error.localizedDescription)
            }
            isGeocoding = false
        }
    }
}
