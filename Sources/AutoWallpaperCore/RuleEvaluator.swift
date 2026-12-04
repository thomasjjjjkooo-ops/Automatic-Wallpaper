import Foundation

public struct RuleEvaluator: Sendable {
    public init() {}

    public func matches(
        rule: WallpaperRule,
        snapshot: EnvironmentSnapshot,
        calendar: Calendar = .current
    ) -> Bool {
        guard rule.isEnabled else { return false }
        return matches(conditions: rule.conditions, snapshot: snapshot, calendar: calendar)
    }

    public func matches(
        conditions: RuleConditions,
        snapshot: EnvironmentSnapshot,
        calendar: Calendar = .current
    ) -> Bool {
        var results: [Bool] = []

        if let timeRange = conditions.timeRange {
            results.append(matches(timeRange: timeRange, date: snapshot.date, calendar: calendar))
        }
        if let location = conditions.location {
            results.append(matches(location: location, snapshot: snapshot))
        }
        if let appearance = conditions.appearance {
            results.append(snapshot.appearance == appearance)
        }
        if let powerSource = conditions.powerSource {
            results.append(snapshot.powerSource == powerSource)
        }

        if results.isEmpty {
            return true
        }

        switch conditions.matchLogic {
        case .all:
            return results.allSatisfy { $0 }
        case .any:
            return results.contains(true)
        case .none:
            return results.allSatisfy { !$0 }
        }
    }

    public func matches(
        timeRange: TimeRangeCondition,
        date: Date,
        calendar: Calendar = .current
    ) -> Bool {
        let now = TimeOfDay.from(date: date, calendar: calendar)
        let todayWeekday = calendar.component(.weekday, from: date)
        let weekdays = timeRange.weekdays

        let weekdayAllowed: (Int) -> Bool = { wd in
            weekdays.isEmpty || weekdays.contains(wd)
        }

        let isInside: Bool
        // Exact equal start and end means full 24h window.
        if timeRange.start == timeRange.end {
            isInside = weekdayAllowed(todayWeekday)
        } else if timeRange.start < timeRange.end {
            isInside = weekdayAllowed(todayWeekday)
                && now >= timeRange.start
                && now < timeRange.end
        } else {
            // Overnight range, e.g., 22:00 -> 06:00
            if now >= timeRange.start {
                isInside = weekdayAllowed(todayWeekday)
            } else if now < timeRange.end {
                let yesterdayWeekday = todayWeekday == 1 ? 7 : todayWeekday - 1
                isInside = weekdayAllowed(yesterdayWeekday)
            } else {
                isInside = false
            }
        }

        return timeRange.isNegated ? !isInside : isInside
    }

    public func matches(
        location: LocationCondition,
        snapshot: EnvironmentSnapshot
    ) -> Bool {
        switch location.matchMode {
        case .radius:
            guard let target = location.coordinate,
                  let current = snapshot.coordinate else {
                return false
            }
            let distance = Self.haversineDistanceMeters(from: target, to: current)
            let isInside = distance <= location.radiusMeters
            return location.isNegated ? !isInside : isInside

        case .addressKeyword:
            let keyword = location.addressKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !keyword.isEmpty,
                  let currentAddress = snapshot.addressText,
                  !currentAddress.isEmpty else {
                return false
            }
            let containsKeyword = currentAddress.localizedCaseInsensitiveContains(keyword)
            return location.isNegated ? !containsKeyword : containsKeyword
        }
    }

    public func firstMatchingRule(
        in rules: [WallpaperRule],
        snapshot: EnvironmentSnapshot,
        calendar: Calendar = .current,
        requireWallpapers: Bool = true
    ) -> WallpaperRule? {
        rules.first { rule in
            guard matches(rule: rule, snapshot: snapshot, calendar: calendar) else {
                return false
            }
            if requireWallpapers {
                return !rule.wallpapers.isEmpty
            }
            return true
        }
    }

    public func selectNextWallpaper<R: RandomNumberGenerator>(
        from wallpapers: [WallpaperItem],
        currentPath: String?,
        order: RotationOrder,
        rng: inout R
    ) -> WallpaperItem? {
        guard !wallpapers.isEmpty else { return nil }
        if wallpapers.count == 1 { return wallpapers[0] }

        switch order {
        case .sequential:
            guard let currentPath,
                  let currentIndex = wallpapers.firstIndex(where: { $0.path == currentPath }) else {
                return wallpapers[0]
            }
            let nextIndex = (currentIndex + 1) % wallpapers.count
            return wallpapers[nextIndex]

        case .random:
            let candidates = wallpapers.filter { $0.path != currentPath }
            if let picked = candidates.randomElement(using: &rng) {
                return picked
            }
            return wallpapers.randomElement(using: &rng)
        }
    }

    public func selectNextWallpaper(
        from wallpapers: [WallpaperItem],
        currentPath: String?,
        order: RotationOrder
    ) -> WallpaperItem? {
        var rng = SystemRandomNumberGenerator()
        return selectNextWallpaper(from: wallpapers, currentPath: currentPath, order: order, rng: &rng)
    }

    public static func haversineDistanceMeters(from a: GeoCoordinate, to b: GeoCoordinate) -> Double {
        let earthRadius = 6_371_000.0
        let dLat = (b.latitude - a.latitude) * .pi / 180.0
        let dLon = (b.longitude - a.longitude) * .pi / 180.0
        let lat1 = a.latitude * .pi / 180.0
        let lat2 = b.latitude * .pi / 180.0

        let sinDLat = sin(dLat / 2.0)
        let sinDLon = sin(dLon / 2.0)
        let h = sinDLat * sinDLat + cos(lat1) * cos(lat2) * sinDLon * sinDLon
        let c = 2.0 * atan2(sqrt(h), sqrt(max(0.0, 1.0 - h)))
        return earthRadius * c
    }
}
