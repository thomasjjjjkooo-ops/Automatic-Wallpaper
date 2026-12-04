import Foundation

public struct GeoCoordinate: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public var formattedString: String {
        String(format: "%.5f, %.5f", latitude, longitude)
    }
}

public struct WallpaperItem: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var path: String
    public var addedAt: Date

    public init(id: UUID = UUID(), path: String, addedAt: Date = Date()) {
        self.id = id
        self.path = path
        self.addedAt = addedAt
    }

    public var url: URL {
        URL(fileURLWithPath: path)
    }

    public var filename: String {
        url.lastPathComponent
    }

    public var fileExists: Bool {
        FileManager.default.fileExists(atPath: path)
    }
}

public enum WallpaperScaling: String, Codable, CaseIterable, Identifiable, Sendable {
    case fill
    case fit
    case stretch
    case center

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fill: return L10n.t("scaling.fill")
        case .fit: return L10n.t("scaling.fit")
        case .stretch: return L10n.t("scaling.stretch")
        case .center: return L10n.t("scaling.center")
        }
    }
}

public enum RotationOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case sequential
    case random

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sequential: return L10n.t("rotation.sequential")
        case .random: return L10n.t("rotation.random")
        }
    }
}

public enum ScreenTarget: Codable, Hashable, Sendable {
    case all
    case main
    case specific(String)

    public var displayName: String {
        switch self {
        case .all: return L10n.t("screen.all")
        case .main: return L10n.t("screen.main")
        case .specific(let name): return L10n.f("screen.specific", name)
        }
    }
}

public struct TimeOfDay: Codable, Hashable, Comparable, Sendable {
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = max(0, min(23, hour))
        self.minute = max(0, min(59, minute))
    }

    public var minutesSinceMidnight: Int {
        hour * 60 + minute
    }

    public var formatted: String {
        String(format: "%02d:%02d", hour, minute)
    }

    public static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool {
        lhs.minutesSinceMidnight < rhs.minutesSinceMidnight
    }

    public func toDate(on referenceDate: Date = Date(), calendar: Calendar = .current) -> Date {
        var components = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        components.hour = hour
        components.minute = minute
        components.second = 0
        return calendar.date(from: components) ?? referenceDate
    }

    public static func from(date: Date, calendar: Calendar = .current) -> TimeOfDay {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return TimeOfDay(hour: comps.hour ?? 0, minute: comps.minute ?? 0)
    }
}

public struct TimeRangeCondition: Codable, Hashable, Sendable {
    public var start: TimeOfDay
    public var end: TimeOfDay
    /// Empty means every day. Values follow Calendar weekday: 1 = Sun ... 7 = Sat.
    public var weekdays: Set<Int>
    /// When true, matches outside the configured time/weekday window.
    public var isNegated: Bool

    public init(
        start: TimeOfDay = TimeOfDay(hour: 8, minute: 0),
        end: TimeOfDay = TimeOfDay(hour: 18, minute: 0),
        weekdays: Set<Int> = [],
        isNegated: Bool = false
    ) {
        self.start = start
        self.end = end
        self.weekdays = weekdays
        self.isNegated = isNegated
    }

    private enum CodingKeys: String, CodingKey {
        case start, end, weekdays, isNegated
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.start = try c.decode(TimeOfDay.self, forKey: .start)
        self.end = try c.decode(TimeOfDay.self, forKey: .end)
        self.weekdays = try c.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? []
        self.isNegated = try c.decodeIfPresent(Bool.self, forKey: .isNegated) ?? false
    }

    public var summary: String {
        let range = "\(start.formatted) - \(end.formatted)"
        let base: String
        if weekdays.isEmpty || weekdays.count == 7 {
            base = L10n.f("time.everyday", range)
        } else if weekdays == [2, 3, 4, 5, 6] {
            base = L10n.f("time.weekdays", range)
        } else if weekdays == [1, 7] {
            base = L10n.f("time.weekends", range)
        } else {
            let ordered = [2, 3, 4, 5, 6, 7, 1]
                .filter { weekdays.contains($0) }
                .map { L10n.t("day.\($0)") }
            base = L10n.f("time.customDays", ordered.joined(separator: L10n.t("day.sep")), range)
        }
        return isNegated ? L10n.f("time.negated", base) : base
    }
}

public enum LocationMatchMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case radius
    case addressKeyword

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .radius: return L10n.t("loc.mode.radius")
        case .addressKeyword: return L10n.t("loc.mode.keyword")
        }
    }
}

public struct LocationCondition: Codable, Hashable, Sendable {
    public var label: String
    public var matchMode: LocationMatchMode
    public var coordinate: GeoCoordinate?
    public var radiusMeters: Double
    public var addressKeyword: String
    /// When true, matches outside the radius geofence or when address does not contain keyword.
    public var isNegated: Bool

    public init(
        label: String = L10n.t("loc.defaultLabel"),
        matchMode: LocationMatchMode = .addressKeyword,
        coordinate: GeoCoordinate? = nil,
        radiusMeters: Double = 1000,
        addressKeyword: String = "",
        isNegated: Bool = false
    ) {
        self.label = label
        self.matchMode = matchMode
        self.coordinate = coordinate
        self.radiusMeters = max(50, radiusMeters)
        self.addressKeyword = addressKeyword
        self.isNegated = isNegated
    }

    private enum CodingKeys: String, CodingKey {
        case label, matchMode, coordinate, radiusMeters, addressKeyword, isNegated
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.label = try c.decodeIfPresent(String.self, forKey: .label) ?? L10n.t("loc.defaultLabel")
        self.matchMode = try c.decodeIfPresent(LocationMatchMode.self, forKey: .matchMode) ?? .addressKeyword
        self.coordinate = try c.decodeIfPresent(GeoCoordinate.self, forKey: .coordinate)
        self.radiusMeters = max(50, try c.decodeIfPresent(Double.self, forKey: .radiusMeters) ?? 1000)
        self.addressKeyword = try c.decodeIfPresent(String.self, forKey: .addressKeyword) ?? ""
        self.isNegated = try c.decodeIfPresent(Bool.self, forKey: .isNegated) ?? false
    }

    public var summary: String {
        switch matchMode {
        case .radius:
            let radiusText = radiusMeters >= 1000
                ? String(format: "%.1f km", radiusMeters / 1000.0)
                : "\(Int(radiusMeters)) m"
            let placeName: String
            if !label.isEmpty {
                placeName = label
            } else if let coordinate {
                placeName = coordinate.formattedString
            } else {
                return L10n.t("loc.noCoord")
            }
            return isNegated
                ? L10n.f("loc.radiusOutsideSummary", placeName, radiusText)
                : L10n.f("loc.radiusSummary", placeName, radiusText)
        case .addressKeyword:
            let kw = addressKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !kw.isEmpty else { return L10n.t("loc.noKeyword") }
            return isNegated
                ? L10n.f("loc.keywordExcludeSummary", kw)
                : L10n.f("loc.keywordSummary", kw)
        }
    }
}

public enum AppearanceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .light: return L10n.t("appearance.light")
        case .dark: return L10n.t("appearance.dark")
        }
    }
}

public enum PowerSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case acPower
    case battery

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .acPower: return L10n.t("power.ac")
        case .battery: return L10n.t("power.battery")
        }
    }
}

public enum ConditionMatchLogic: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case any
    case none

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: return L10n.t("logic.all")
        case .any: return L10n.t("logic.any")
        case .none: return L10n.t("logic.none")
        }
    }
}

public struct RuleConditions: Codable, Hashable, Sendable {
    public var matchLogic: ConditionMatchLogic
    public var timeRange: TimeRangeCondition?
    public var location: LocationCondition?
    public var appearance: AppearanceMode?
    public var powerSource: PowerSource?

    public init(
        matchLogic: ConditionMatchLogic = .all,
        timeRange: TimeRangeCondition? = nil,
        location: LocationCondition? = nil,
        appearance: AppearanceMode? = nil,
        powerSource: PowerSource? = nil
    ) {
        self.matchLogic = matchLogic
        self.timeRange = timeRange
        self.location = location
        self.appearance = appearance
        self.powerSource = powerSource
    }

    public var hasAnyCondition: Bool {
        timeRange != nil || location != nil || appearance != nil || powerSource != nil
    }

    public var summaryParts: [String] {
        var parts: [String] = []
        if let timeRange {
            parts.append(L10n.f("cond.time", timeRange.summary))
        }
        if let location {
            parts.append(L10n.f("cond.location", location.summary))
        }
        if let appearance {
            parts.append(L10n.f("cond.appearance", appearance.displayName))
        }
        if let powerSource {
            parts.append(L10n.f("cond.power", powerSource.displayName))
        }
        return parts
    }

    public var summary: String {
        let parts = summaryParts
        if parts.isEmpty {
            return L10n.t("cond.none")
        }
        switch matchLogic {
        case .all:
            return parts.joined(separator: L10n.t("cond.join.all"))
        case .any:
            return parts.joined(separator: L10n.t("cond.join.any"))
        case .none:
            return L10n.f("cond.join.noneWrapper", parts.joined(separator: L10n.t("cond.join.any")))
        }
    }
}

public struct WallpaperRule: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var conditions: RuleConditions
    public var wallpapers: [WallpaperItem]
    public var rotationOrder: RotationOrder
    /// 0 means only switch when rule becomes active; >0 rotates among rule's wallpapers every N minutes.
    public var rotationIntervalMinutes: Int
    public var scaling: WallpaperScaling
    public var screenTarget: ScreenTarget

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        conditions: RuleConditions = RuleConditions(),
        wallpapers: [WallpaperItem] = [],
        rotationOrder: RotationOrder = .sequential,
        rotationIntervalMinutes: Int = 30,
        scaling: WallpaperScaling = .fill,
        screenTarget: ScreenTarget = .all
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.conditions = conditions
        self.wallpapers = wallpapers
        self.rotationOrder = rotationOrder
        self.rotationIntervalMinutes = max(0, rotationIntervalMinutes)
        self.scaling = scaling
        self.screenTarget = screenTarget
    }

    public var existingWallpapers: [WallpaperItem] {
        wallpapers.filter(\.fileExists)
    }
}

public struct SimulatedLocation: Codable, Hashable, Sendable {
    public var isEnabled: Bool
    public var addressText: String
    public var coordinate: GeoCoordinate?

    public init(isEnabled: Bool = false, addressText: String = "", coordinate: GeoCoordinate? = nil) {
        self.isEnabled = isEnabled
        self.addressText = addressText
        self.coordinate = coordinate
    }
}

public struct EnvironmentSnapshot: Equatable, Sendable {
    public var date: Date
    public var coordinate: GeoCoordinate?
    public var addressText: String?
    public var appearance: AppearanceMode
    public var powerSource: PowerSource

    public init(
        date: Date = Date(),
        coordinate: GeoCoordinate? = nil,
        addressText: String? = nil,
        appearance: AppearanceMode = .light,
        powerSource: PowerSource = .acPower
    ) {
        self.date = date
        self.coordinate = coordinate
        self.addressText = addressText
        self.appearance = appearance
        self.powerSource = powerSource
    }
}

public struct SwitchHistoryEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var ruleName: String
    public var wallpaperPath: String
    public var reason: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        ruleName: String,
        wallpaperPath: String,
        reason: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.ruleName = ruleName
        self.wallpaperPath = wallpaperPath
        self.reason = reason
    }

    public var wallpaperFilename: String {
        URL(fileURLWithPath: wallpaperPath).lastPathComponent
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public var isAutomationEnabled: Bool
    public var checkIntervalSeconds: Int
    public var rules: [WallpaperRule]
    public var defaultWallpapers: [WallpaperItem]
    public var defaultScaling: WallpaperScaling
    public var defaultRotationOrder: RotationOrder
    public var defaultRotationIntervalMinutes: Int
    public var simulatedLocation: SimulatedLocation
    public var launchAtLogin: Bool
    public var language: AppLanguage

    public init(
        isAutomationEnabled: Bool = true,
        checkIntervalSeconds: Int = 30,
        rules: [WallpaperRule] = AppConfig.starterRules(),
        defaultWallpapers: [WallpaperItem] = [],
        defaultScaling: WallpaperScaling = .fill,
        defaultRotationOrder: RotationOrder = .sequential,
        defaultRotationIntervalMinutes: Int = 60,
        simulatedLocation: SimulatedLocation = SimulatedLocation(),
        launchAtLogin: Bool = false,
        language: AppLanguage = .system
    ) {
        self.isAutomationEnabled = isAutomationEnabled
        self.checkIntervalSeconds = max(5, checkIntervalSeconds)
        self.rules = rules
        self.defaultWallpapers = defaultWallpapers
        self.defaultScaling = defaultScaling
        self.defaultRotationOrder = defaultRotationOrder
        self.defaultRotationIntervalMinutes = max(0, defaultRotationIntervalMinutes)
        self.simulatedLocation = simulatedLocation
        self.launchAtLogin = launchAtLogin
        self.language = language
    }

    private enum CodingKeys: String, CodingKey {
        case isAutomationEnabled
        case checkIntervalSeconds
        case rules
        case defaultWallpapers
        case defaultScaling
        case defaultRotationOrder
        case defaultRotationIntervalMinutes
        case simulatedLocation
        case launchAtLogin
        case language
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.isAutomationEnabled = try c.decodeIfPresent(Bool.self, forKey: .isAutomationEnabled) ?? true
        self.checkIntervalSeconds = max(5, try c.decodeIfPresent(Int.self, forKey: .checkIntervalSeconds) ?? 30)
        self.rules = try c.decodeIfPresent([WallpaperRule].self, forKey: .rules) ?? Self.starterRules()
        self.defaultWallpapers = try c.decodeIfPresent([WallpaperItem].self, forKey: .defaultWallpapers) ?? []
        self.defaultScaling = try c.decodeIfPresent(WallpaperScaling.self, forKey: .defaultScaling) ?? .fill
        self.defaultRotationOrder = try c.decodeIfPresent(RotationOrder.self, forKey: .defaultRotationOrder) ?? .sequential
        self.defaultRotationIntervalMinutes = max(0, try c.decodeIfPresent(Int.self, forKey: .defaultRotationIntervalMinutes) ?? 60)
        self.simulatedLocation = try c.decodeIfPresent(SimulatedLocation.self, forKey: .simulatedLocation) ?? SimulatedLocation()
        self.launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        self.language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
    }

    public static func starterRules() -> [WallpaperRule] {
        [
            WallpaperRule(
                name: L10n.t("starter.dayWork"),
                isEnabled: true,
                conditions: RuleConditions(
                    matchLogic: .all,
                    timeRange: TimeRangeCondition(
                        start: TimeOfDay(hour: 8, minute: 0),
                        end: TimeOfDay(hour: 18, minute: 30),
                        weekdays: [2, 3, 4, 5, 6]
                    )
                ),
                wallpapers: [],
                rotationOrder: .sequential,
                rotationIntervalMinutes: 60
            ),
            WallpaperRule(
                name: L10n.t("starter.nightCare"),
                isEnabled: true,
                conditions: RuleConditions(
                    matchLogic: .any,
                    timeRange: TimeRangeCondition(
                        start: TimeOfDay(hour: 19, minute: 0),
                        end: TimeOfDay(hour: 7, minute: 0)
                    ),
                    appearance: .dark
                ),
                wallpapers: [],
                rotationOrder: .random,
                rotationIntervalMinutes: 30
            )
        ]
    }
}
