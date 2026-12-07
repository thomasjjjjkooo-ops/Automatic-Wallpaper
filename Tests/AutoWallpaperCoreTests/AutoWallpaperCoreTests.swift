import Foundation
import Testing
@testable import AutoWallpaperCore

@Suite("RuleEvaluator & Core Tests")
struct AutoWallpaperCoreTests {
    private let evaluator = RuleEvaluator()

    private func makeDate(year: Int = 2026, month: Int = 12, day: Int = 4, hour: Int, minute: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: 0)
        return cal.date(from: comps)!
    }

    private func makeCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return cal
    }

    @Test("Daytime time range matches inside and rejects outside")
    func testDaytimeRange() {
        let cal = makeCalendar()
        let condition = TimeRangeCondition(
            start: TimeOfDay(hour: 9, minute: 0),
            end: TimeOfDay(hour: 18, minute: 0)
        )
        #expect(evaluator.matches(timeRange: condition, date: makeDate(hour: 9, minute: 0), calendar: cal))
        #expect(evaluator.matches(timeRange: condition, date: makeDate(hour: 13, minute: 30), calendar: cal))
        #expect(!evaluator.matches(timeRange: condition, date: makeDate(hour: 18, minute: 0), calendar: cal))
        #expect(!evaluator.matches(timeRange: condition, date: makeDate(hour: 8, minute: 59), calendar: cal))
    }

    @Test("Overnight time range respects previous day weekday after midnight")
    func testOvernightTimeRangeWithWeekdays() {
        let cal = makeCalendar()
        // 2026-12-04 is Friday (weekday = 6), 2026-12-05 is Saturday (weekday = 7)
        let weekdayNight = TimeRangeCondition(
            start: TimeOfDay(hour: 22, minute: 0),
            end: TimeOfDay(hour: 6, minute: 0),
            weekdays: [6] // Friday night into early Saturday morning
        )
        #expect(evaluator.matches(timeRange: weekdayNight, date: makeDate(day: 4, hour: 23, minute: 0), calendar: cal))
        #expect(evaluator.matches(timeRange: weekdayNight, date: makeDate(day: 5, hour: 2, minute: 30), calendar: cal))
        #expect(!evaluator.matches(timeRange: weekdayNight, date: makeDate(day: 5, hour: 23, minute: 0), calendar: cal))
        #expect(!evaluator.matches(timeRange: weekdayNight, date: makeDate(day: 5, hour: 7, minute: 0), calendar: cal))
    }

    @Test("Location radius geofence and address keyword matching")
    func testLocationMatching() {
        let shanghaiCenter = GeoCoordinate(latitude: 31.2304, longitude: 121.4737)
        let nearbyPoint = GeoCoordinate(latitude: 31.2330, longitude: 121.4750) // ~315 m away
        let beijingPoint = GeoCoordinate(latitude: 39.9042, longitude: 116.4074)

        let radiusCondition = LocationCondition(
            label: "上海人民广场",
            matchMode: .radius,
            coordinate: shanghaiCenter,
            radiusMeters: 500
        )

        let nearSnapshot = EnvironmentSnapshot(coordinate: nearbyPoint, addressText: "中国 上海市 黄浦区")
        let farSnapshot = EnvironmentSnapshot(coordinate: beijingPoint, addressText: "中国 北京市 东城区")

        #expect(evaluator.matches(location: radiusCondition, snapshot: nearSnapshot))
        #expect(!evaluator.matches(location: radiusCondition, snapshot: farSnapshot))

        let keywordCondition = LocationCondition(
            matchMode: .addressKeyword,
            addressKeyword: "上海"
        )
        #expect(evaluator.matches(location: keywordCondition, snapshot: nearSnapshot))
        #expect(!evaluator.matches(location: keywordCondition, snapshot: farSnapshot))
    }

    @Test("Combined ALL vs ANY condition logic")
    func testCombinedConditionLogic() {
        let cal = makeCalendar()
        let snapshot = EnvironmentSnapshot(
            date: makeDate(hour: 21, minute: 0),
            coordinate: nil,
            addressText: "中国 上海市 浦东新区",
            appearance: .dark,
            powerSource: .battery
        )

        let allRule = WallpaperRule(
            name: "ALL Rule",
            conditions: RuleConditions(
                matchLogic: .all,
                location: LocationCondition(matchMode: .addressKeyword, addressKeyword: "上海"),
                appearance: .dark,
                powerSource: .acPower // Does not match battery
            )
        )
        #expect(!evaluator.matches(rule: allRule, snapshot: snapshot, calendar: cal))

        var anyRule = allRule
        anyRule.conditions.matchLogic = .any
        #expect(evaluator.matches(rule: anyRule, snapshot: snapshot, calendar: cal))
    }

    @Test("Sequential and random wallpaper rotation")
    func testWallpaperSelection() {
        let items = [
            WallpaperItem(path: "/tmp/a.jpg"),
            WallpaperItem(path: "/tmp/b.jpg"),
            WallpaperItem(path: "/tmp/c.jpg")
        ]

        let first = evaluator.selectNextWallpaper(from: items, currentPath: nil, order: .sequential)
        #expect(first?.path == "/tmp/a.jpg")

        let second = evaluator.selectNextWallpaper(from: items, currentPath: "/tmp/a.jpg", order: .sequential)
        #expect(second?.path == "/tmp/b.jpg")

        let wrapped = evaluator.selectNextWallpaper(from: items, currentPath: "/tmp/c.jpg", order: .sequential)
        #expect(wrapped?.path == "/tmp/a.jpg")

        let randomNext = evaluator.selectNextWallpaper(from: items, currentPath: "/tmp/b.jpg", order: .random)
        #expect(randomNext != nil)
        #expect(randomNext?.path != "/tmp/b.jpg")
    }

    @Test("ConfigStore persistence round-trip and WallpaperFileImporter deduplication")
    func testConfigPersistenceAndImporter() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AutoWallpaperTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let img1 = tempDir.appendingPathComponent("wall1.png")
        let img2 = tempDir.appendingPathComponent("wall2.heic")
        let txt = tempDir.appendingPathComponent("notes.txt")
        try Data([0x89, 0x50]).write(to: img1)
        try Data([0x00, 0x01]).write(to: img2)
        try Data("hello".utf8).write(to: txt)

        let imported = WallpaperFileImporter.importItems(from: [tempDir])
        #expect(imported.count == 2)
        #expect(Set(imported.map(\.filename)) == ["wall1.png", "wall2.heic"])

        // Deduplication check
        let importedAgain = WallpaperFileImporter.importItems(from: [img1, img2], existing: imported)
        #expect(importedAgain.isEmpty)

        // Persistence check
        let store = ConfigStore(directoryURL: tempDir)
        var config = AppConfig()
        config.checkIntervalSeconds = 45
        config.defaultWallpapers = imported
        try store.saveConfig(config)

        let reloaded = store.loadConfig()
        #expect(reloaded.checkIntervalSeconds == 45)
        #expect(reloaded.defaultWallpapers.count == 2)
    }

    @Test("WallpaperScheduler applies matching rule by simulated address and records history")
    @MainActor
    func testSchedulerEndToEndWithMockApplier() throws {
        final class MockApplier: WallpaperApplying {
            var applied: [(path: String, scaling: WallpaperScaling, target: ScreenTarget)] = []
            func apply(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws {
                applied.append((wallpaper.path, scaling, target))
            }
            func currentDesktopWallpaperPath() -> String? { applied.last?.path }
            func availableScreenNames() -> [String] { ["Built-in Retina Display"] }
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AutoWallpaperSchedulerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let shWall = tempDir.appendingPathComponent("shanghai.jpg")
        let bjWall = tempDir.appendingPathComponent("beijing.jpg")
        let defaultWall = tempDir.appendingPathComponent("default.jpg")
        try Data([0xFF, 0xD8]).write(to: shWall)
        try Data([0xFF, 0xD8]).write(to: bjWall)
        try Data([0xFF, 0xD8]).write(to: defaultWall)

        let store = ConfigStore(directoryURL: tempDir)
        let config = AppConfig(
            isAutomationEnabled: true,
            rules: [
                WallpaperRule(
                    name: "上海壁纸",
                    conditions: RuleConditions(
                        location: LocationCondition(matchMode: .addressKeyword, addressKeyword: "上海")
                    ),
                    wallpapers: [WallpaperItem(path: shWall.path)]
                ),
                WallpaperRule(
                    name: "北京壁纸",
                    conditions: RuleConditions(
                        location: LocationCondition(matchMode: .addressKeyword, addressKeyword: "北京")
                    ),
                    wallpapers: [WallpaperItem(path: bjWall.path)]
                )
            ],
            defaultWallpapers: [WallpaperItem(path: defaultWall.path)],
            simulatedLocation: SimulatedLocation(isEnabled: true, addressText: "中国 上海市 浦东新区")
        )
        try store.saveConfig(config)

        let mock = MockApplier()
        let scheduler = WallpaperScheduler(store: store, applier: mock)

        scheduler.evaluateAndApply(reason: "测试上海")
        #expect(scheduler.activeRuleName == "上海壁纸")
        #expect(mock.applied.last?.path == shWall.path)
        #expect(scheduler.history.count == 1)

        // Switch simulated address to Beijing
        scheduler.config.simulatedLocation.addressText = "中国 北京市 海淀区"
        scheduler.saveConfig(reevaluate: true)
        #expect(scheduler.activeRuleName == "北京壁纸")
        #expect(mock.applied.last?.path == bjWall.path)
        #expect(scheduler.history.count == 2)

        // Switch simulated address to unmatched city -> fallback to default
        scheduler.config.simulatedLocation.addressText = "中国 深圳市 南山区"
        scheduler.saveConfig(reevaluate: true)
        #expect(scheduler.activeRuleName == L10n.t("status.defaultLib"))
        #expect(mock.applied.last?.path == defaultWall.path)
        #expect(scheduler.history.count == 3)
    }

    @Test("SystemWallpaperCatalog discovers built-in macOS wallpapers and resolves .madesktop thumbnails")
    func testSystemWallpaperCatalogDiscovery() {
        let entries = SystemWallpaperCatalog.discoverAll()
        #expect(!entries.isEmpty)
        #expect(entries.contains(where: { $0.category == .builtIn }))
        #expect(entries.contains(where: { $0.category == .solidColors }))

        if let madesktopEntry = entries.first(where: { $0.path.hasSuffix(".madesktop") }) {
            let resolvedPreview = SystemWallpaperCatalog.resolvePreviewPath(for: madesktopEntry.path)
            #expect(resolvedPreview != madesktopEntry.path)
            #expect(FileManager.default.fileExists(atPath: resolvedPreview))
        }
    }

    @Test("External system wallpaper change is detected, preserved during same rule, and cleared on rule switch or manual resume")
    @MainActor
    func testExternalWallpaperModificationStrategy() throws {
        final class MutableMockApplier: WallpaperApplying {
            var currentSystemPath: String?
            var applyCount = 0
            func apply(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws {
                currentSystemPath = wallpaper.path
                applyCount += 1
            }
            func currentDesktopWallpaperPath() -> String? { currentSystemPath }
            func availableScreenNames() -> [String] { ["Built-in Retina Display"] }
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AutoWallpaperExternalModTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let shWall1 = tempDir.appendingPathComponent("sh1.jpg")
        let shWall2 = tempDir.appendingPathComponent("sh2.jpg")
        let bjWall = tempDir.appendingPathComponent("bj.jpg")
        let extWall = tempDir.appendingPathComponent("system_manual.jpg")
        for url in [shWall1, shWall2, bjWall, extWall] {
            try Data([0xFF, 0xD8]).write(to: url)
        }

        let store = ConfigStore(directoryURL: tempDir)
        let config = AppConfig(
            isAutomationEnabled: true,
            rules: [
                WallpaperRule(
                    name: "上海规则",
                    conditions: RuleConditions(
                        location: LocationCondition(matchMode: .addressKeyword, addressKeyword: "上海")
                    ),
                    wallpapers: [WallpaperItem(path: shWall1.path), WallpaperItem(path: shWall2.path)],
                    rotationIntervalMinutes: 1
                ),
                WallpaperRule(
                    name: "北京规则",
                    conditions: RuleConditions(
                        location: LocationCondition(matchMode: .addressKeyword, addressKeyword: "北京")
                    ),
                    wallpapers: [WallpaperItem(path: bjWall.path)]
                )
            ],
            simulatedLocation: SimulatedLocation(isEnabled: true, addressText: "上海市")
        )
        try store.saveConfig(config)

        let mock = MutableMockApplier()
        let scheduler = WallpaperScheduler(store: store, applier: mock, externalChangeGraceSeconds: 0)

        // 1. Apply initial rule
        scheduler.evaluateAndApply(reason: "启动")
        #expect(scheduler.activeRuleName == "上海规则")
        #expect(mock.currentSystemPath == shWall1.path)
        #expect(!scheduler.isExternallyModified)
        let countAfterInitial = mock.applyCount

        // 2. Simulate user changing wallpaper externally in macOS System Settings
        mock.currentSystemPath = extWall.path
        scheduler.evaluateAndApply(reason: "定时检查")

        #expect(scheduler.isExternallyModified)
        #expect(scheduler.externalWallpaperPath == extWall.path)
        #expect(scheduler.currentWallpaperPath == extWall.path)
        // Must NOT overwrite user's wallpaper while still in the same rule
        #expect(mock.applyCount == countAfterInitial)
        #expect(mock.currentSystemPath == extWall.path)
        #expect(scheduler.history.first?.ruleName == L10n.t("history.externalRuleName"))

        // Repeated check on same rule still preserves external wallpaper and does not spam history
        let historyCountBefore = scheduler.history.count
        scheduler.evaluateAndApply(reason: "定时检查")
        #expect(scheduler.isExternallyModified)
        #expect(mock.applyCount == countAfterInitial)
        #expect(scheduler.history.count == historyCountBefore)

        // 3. Switching to a different matching rule automatically resumes and clears external override
        scheduler.config.simulatedLocation.addressText = "北京市"
        scheduler.saveConfig(reevaluate: true)
        #expect(!scheduler.isExternallyModified)
        #expect(scheduler.activeRuleName == "北京规则")
        #expect(mock.currentSystemPath == bjWall.path)

        // 4. External change again + user clicks "立即恢复规则壁纸"
        mock.currentSystemPath = extWall.path
        scheduler.evaluateAndApply(reason: "定时检查")
        #expect(scheduler.isExternallyModified)

        scheduler.resumeFromExternalOverride()
        #expect(!scheduler.isExternallyModified)
        #expect(mock.currentSystemPath == bjWall.path)
    }

    @Test("Multi-language detection, translation lookup, and legacy config compatibility")
    func testLocalizationSupport() throws {
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["zh-Hans-CN"]) == .zhHans)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["zh-Hant-TW"]) == .zhHant)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["ja-JP"]) == .ja)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["en-US"]) == .en)
        #expect(AppLanguage.detectSystemLanguage(preferredLanguages: ["fr-FR"]) == .en)

        #expect(L10n.t("tab.rules", language: .zhHans) == "自动规则")
        #expect(L10n.t("tab.rules", language: .zhHant) == "自動規則")
        #expect(L10n.t("tab.rules", language: .en) == "Rules")
        #expect(L10n.t("tab.rules", language: .ja) == "自動ルール")

        // Ensure legacy config JSON without `language` field decodes cleanly to `.system`
        let legacyJSON = """
        {
          "checkIntervalSeconds": 25,
          "defaultRotationIntervalMinutes": 30,
          "defaultRotationOrder": "sequential",
          "defaultScaling": "fill",
          "defaultWallpapers": [],
          "isAutomationEnabled": true,
          "launchAtLogin": false,
          "rules": [],
          "simulatedLocation": { "addressText": "", "isEnabled": false }
        }
        """
        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data(legacyJSON.utf8))
        #expect(decoded.language == .system)
        #expect(decoded.checkIntervalSeconds == 25)
    }

    @Test("Negated location, negated time range, Match None logic, and legacy decoding")
    func testNegatedConditionsAndMatchNone() throws {
        let cal = makeCalendar()
        let officeCoord = GeoCoordinate(latitude: 31.2304, longitude: 121.4737)
        let nearOffice = GeoCoordinate(latitude: 31.2320, longitude: 121.4745) // ~190m
        let farAway = GeoCoordinate(latitude: 39.9042, longitude: 116.4074)

        // 1. Outside geofence (negated radius)
        let outsideOffice = LocationCondition(
            label: "公司",
            matchMode: .radius,
            coordinate: officeCoord,
            radiusMeters: 500,
            isNegated: true
        )
        #expect(!evaluator.matches(location: outsideOffice, snapshot: EnvironmentSnapshot(coordinate: nearOffice)))
        #expect(evaluator.matches(location: outsideOffice, snapshot: EnvironmentSnapshot(coordinate: farAway)))
        // Unknown location must NOT falsely trigger "outside geofence"
        #expect(!evaluator.matches(location: outsideOffice, snapshot: EnvironmentSnapshot(coordinate: nil)))

        // 2. Excludes address keyword (negated keyword)
        let notInShanghai = LocationCondition(
            matchMode: .addressKeyword,
            addressKeyword: "上海",
            isNegated: true
        )
        #expect(!evaluator.matches(location: notInShanghai, snapshot: EnvironmentSnapshot(addressText: "中国 上海市 浦东新区")))
        #expect(evaluator.matches(location: notInShanghai, snapshot: EnvironmentSnapshot(addressText: "中国 北京市 海淀区")))
        // Unknown address must NOT falsely trigger "excludes keyword"
        #expect(!evaluator.matches(location: notInShanghai, snapshot: EnvironmentSnapshot(addressText: nil)))

        // 3. Outside time range (negated time)
        let outsideWorkHours = TimeRangeCondition(
            start: TimeOfDay(hour: 9, minute: 0),
            end: TimeOfDay(hour: 18, minute: 0),
            isNegated: true
        )
        #expect(!evaluator.matches(timeRange: outsideWorkHours, date: makeDate(hour: 12, minute: 0), calendar: cal))
        #expect(evaluator.matches(timeRange: outsideWorkHours, date: makeDate(hour: 20, minute: 0), calendar: cal))
        #expect(evaluator.matches(timeRange: outsideWorkHours, date: makeDate(hour: 7, minute: 30), calendar: cal))

        // 4. Rule-level Match None (NOR)
        let noneRule = WallpaperRule(
            name: "Neither Shanghai nor Dark",
            conditions: RuleConditions(
                matchLogic: .none,
                location: LocationCondition(matchMode: .addressKeyword, addressKeyword: "上海"),
                appearance: .dark
            )
        )
        #expect(evaluator.matches(
            rule: noneRule,
            snapshot: EnvironmentSnapshot(addressText: "北京市", appearance: .light),
            calendar: cal
        ))
        #expect(!evaluator.matches(
            rule: noneRule,
            snapshot: EnvironmentSnapshot(addressText: "上海市", appearance: .light),
            calendar: cal
        ))
        #expect(!evaluator.matches(
            rule: noneRule,
            snapshot: EnvironmentSnapshot(addressText: "北京市", appearance: .dark),
            calendar: cal
        ))

        // 5. Legacy decoding without `isNegated`
        let legacyLocJSON = #"{"label":"Home","matchMode":"addressKeyword","radiusMeters":500,"addressKeyword":"上海"}"#
        let decodedLoc = try JSONDecoder().decode(LocationCondition.self, from: Data(legacyLocJSON.utf8))
        #expect(!decodedLoc.isNegated)
    }

    @Test("WallpaperStoreSync propagates newly applied wallpaper across all Spaces and respects display target")
    func testWallpaperStoreSyncAcrossSpaces() throws {
        func makeDesktopEntry(urlString: String, provider: String, type: String, date: Date) throws -> [String: Any] {
            let configObj: [String: Any] = [
                "type": type,
                "url": ["relative": urlString]
            ]
            let configData = try PropertyListSerialization.data(
                fromPropertyList: configObj,
                format: .binary,
                options: 0
            )
            return [
                "LastSet": date,
                "LastUse": date,
                "Content": [
                    "Choices": [
                        [
                            "Provider": provider,
                            "Files": [] as [[String: Any]],
                            "Configuration": configData
                        ]
                    ],
                    "EncodedOptionValues": Data([0x01, 0x02, 0x03]),
                    "Shuffle": "$null"
                ]
            ]
        }

        let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
        let newDate = Date(timeIntervalSince1970: 1_700_005_000)
        let newPath = "/System/Library/Desktop Pictures/Motion Blue.madesktop"
        let newURLString = URL(fileURLWithPath: newPath).absoluteString
        let oldPath = "/Users/l/Documents/壁纸/old_card.png"
        let oldURLString = URL(fileURLWithPath: oldPath).absoluteString

        let newDesktop = try makeDesktopEntry(
            urlString: newURLString,
            provider: "com.apple.wallpaper.choice.dynamic",
            type: "systemDesktopPicture",
            date: newDate
        )
        let oldDesktop = try makeDesktopEntry(
            urlString: oldURLString,
            provider: "com.apple.wallpaper.choice.image",
            type: "imageFile",
            date: oldDate
        )

        let display1 = "37D8832A-2D66-02CA-B9F7-8F30A301B230"
        let display2 = "21766F73-117D-446E-B17C-40C1D051DB8E"

        // Space "" (Desktop 1) was just updated by NSWorkspace.setDesktopImageURL;
        // Space "SPACE-2" (Desktop 2) still has the old wallpaper.
        let root: [String: Any] = [
            "SystemDefault": ["Type": "individual", "Desktop": newDesktop],
            "Displays": [
                display1: ["Type": "individual", "Desktop": newDesktop],
                display2: ["Type": "individual", "Desktop": oldDesktop]
            ],
            "Spaces": [
                "": [
                    "Default": ["Desktop": newDesktop],
                    "Displays": [
                        display1: ["Desktop": newDesktop],
                        display2: ["Desktop": oldDesktop]
                    ]
                ],
                "SPACE-2": [
                    "Default": ["Desktop": oldDesktop],
                    "Displays": [
                        display1: ["Desktop": oldDesktop],
                        display2: ["Desktop": oldDesktop]
                    ]
                ]
            ]
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)

        // 1. Target single display (display1): updates display1 in SPACE-2, leaves display2 untouched.
        let singleResult = try #require(WallpaperStoreSync.propagateDesktopToAllSpaces(
            plistData: plistData,
            targetDisplayUUIDs: [display1],
            applyAllDisplays: false,
            expectedWallpaperPath: newPath
        ))
        #expect(singleResult.foundMatchingDesktop)
        #expect(singleResult.didModify)
        let singleRoot = try #require(
            PropertyListSerialization.propertyList(from: singleResult.updatedData, options: [], format: nil) as? [String: Any]
        )
        let singleSpaces = try #require(singleRoot["Spaces"] as? [String: Any])
        let singleSpace2 = try #require(singleSpaces["SPACE-2"] as? [String: Any])
        let singleSpace2Displays = try #require(singleSpace2["Displays"] as? [String: Any])
        let singleDisp1Desktop = try #require((singleSpace2Displays[display1] as? [String: Any])?["Desktop"] as? [String: Any])
        let singleDisp2Desktop = try #require((singleSpace2Displays[display2] as? [String: Any])?["Desktop"] as? [String: Any])
        #expect(WallpaperStoreSync.extractWallpaperPath(from: singleDisp1Desktop) == newPath)
        #expect(WallpaperStoreSync.extractWallpaperPath(from: singleDisp2Desktop) == oldPath)

        // 2. Target All Displays: updates both displays and Default across all Spaces.
        let allResult = try #require(WallpaperStoreSync.propagateDesktopToAllSpaces(
            plistData: plistData,
            targetDisplayUUIDs: [display1, display2],
            applyAllDisplays: true,
            expectedWallpaperPath: newPath
        ))
        #expect(allResult.foundMatchingDesktop)
        #expect(allResult.didModify)
        let allRoot = try #require(
            PropertyListSerialization.propertyList(from: allResult.updatedData, options: [], format: nil) as? [String: Any]
        )
        let allSpaces = try #require(allRoot["Spaces"] as? [String: Any])
        let allSpace2 = try #require(allSpaces["SPACE-2"] as? [String: Any])
        let allSpace2Default = try #require((allSpace2["Default"] as? [String: Any])?["Desktop"] as? [String: Any])
        let allSpace2Displays = try #require(allSpace2["Displays"] as? [String: Any])
        let allDisp1Desktop = try #require((allSpace2Displays[display1] as? [String: Any])?["Desktop"] as? [String: Any])
        let allDisp2Desktop = try #require((allSpace2Displays[display2] as? [String: Any])?["Desktop"] as? [String: Any])
        #expect(WallpaperStoreSync.extractWallpaperPath(from: allSpace2Default) == newPath)
        #expect(WallpaperStoreSync.extractWallpaperPath(from: allDisp1Desktop) == newPath)
        #expect(WallpaperStoreSync.extractWallpaperPath(from: allDisp2Desktop) == newPath)

        // 3. Re-running on already-synced plist is a no-op (avoids redundant WallpaperAgent restart).
        let idempotentResult = try #require(WallpaperStoreSync.propagateDesktopToAllSpaces(
            plistData: allResult.updatedData,
            targetDisplayUUIDs: [display1, display2],
            applyAllDisplays: true,
            expectedWallpaperPath: newPath
        ))
        #expect(idempotentResult.foundMatchingDesktop)
        #expect(!idempotentResult.didModify)

        // 4. Unflushed / mismatched expected wallpaper reports foundMatchingDesktop == false.
        let unflushedResult = try #require(WallpaperStoreSync.propagateDesktopToAllSpaces(
            plistData: plistData,
            targetDisplayUUIDs: [display1],
            applyAllDisplays: true,
            expectedWallpaperPath: "/Users/l/never_written.jpg"
        ))
        #expect(!unflushedResult.foundMatchingDesktop)
        #expect(!unflushedResult.didModify)
    }

    @Test("WallpaperScheduler syncs newly entered Space without advancing rotation or triggering external override")
    @MainActor
    func testSchedulerSpaceSwitchSync() throws {
        final class SpaceAwareMockApplier: WallpaperApplying {
            var activeSpaceIndex = 0
            var spaceWallpapers: [Int: String] = [0: "/tmp/old_space0.jpg", 1: "/tmp/old_space1.jpg"]
            var fullApplyCount = 0
            var activeSpaceSyncCount = 0

            func apply(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws {
                spaceWallpapers[activeSpaceIndex] = wallpaper.path
                fullApplyCount += 1
            }

            func applyToActiveSpace(wallpaper: WallpaperItem, scaling: WallpaperScaling, target: ScreenTarget) throws {
                spaceWallpapers[activeSpaceIndex] = wallpaper.path
                activeSpaceSyncCount += 1
            }

            func currentDesktopWallpaperPath() -> String? {
                spaceWallpapers[activeSpaceIndex]
            }

            func currentDesktopWallpaperPaths(for target: ScreenTarget) -> [String] {
                spaceWallpapers[activeSpaceIndex].map { [$0] } ?? []
            }

            func availableScreenNames() -> [String] { ["Built-in Retina Display"] }
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AutoWallpaperSpaceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let wall1 = tempDir.appendingPathComponent("w1.jpg")
        let wall2 = tempDir.appendingPathComponent("w2.jpg")
        try Data([0xFF, 0xD8]).write(to: wall1)
        try Data([0xFF, 0xD8]).write(to: wall2)

        let store = ConfigStore(directoryURL: tempDir)
        let config = AppConfig(
            isAutomationEnabled: true,
            rules: [
                WallpaperRule(
                    name: "地点1",
                    conditions: RuleConditions(),
                    wallpapers: [WallpaperItem(path: wall1.path), WallpaperItem(path: wall2.path)],
                    rotationIntervalMinutes: 60,
                    screenTarget: .all
                )
            ]
        )
        try store.saveConfig(config)

        let mock = SpaceAwareMockApplier()
        let scheduler = WallpaperScheduler(store: store, applier: mock, externalChangeGraceSeconds: 0)

        // Apply on Space 0
        scheduler.evaluateAndApply(reason: "启动")
        #expect(mock.spaceWallpapers[0] == wall1.path)
        #expect(mock.spaceWallpapers[1] == "/tmp/old_space1.jpg")
        #expect(scheduler.history.count == 1)

        // User switches to Space 1 (still holding old wallpaper)
        mock.activeSpaceIndex = 1
        scheduler.handleActiveSpaceDidChange()

        // Space 1 is synced to wall1 without advancing to wall2, without adding history, and without external override
        #expect(mock.spaceWallpapers[1] == wall1.path)
        #expect(mock.activeSpaceSyncCount == 1)
        #expect(scheduler.history.count == 1)
        #expect(!scheduler.isExternallyModified)

        // Switching back to Space 0 (already wall1) is a no-op
        mock.activeSpaceIndex = 0
        scheduler.handleActiveSpaceDidChange()
        #expect(mock.activeSpaceSyncCount == 1)
    }
}
