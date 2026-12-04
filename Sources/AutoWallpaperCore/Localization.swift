import Foundation

public enum AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en
    case ja

    public var id: String { rawValue }

    public var nativeDisplayName: String {
        switch self {
        case .system: return L10n.t("lang.system")
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        case .ja: return "日本語"
        }
    }

    public var resolved: ResolvedLanguage {
        switch self {
        case .zhHans: return .zhHans
        case .zhHant: return .zhHant
        case .en: return .en
        case .ja: return .ja
        case .system:
            return Self.detectSystemLanguage()
        }
    }

    public static func detectSystemLanguage(preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedLanguage {
        for raw in preferredLanguages {
            let code = raw.lowercased()
            if code.hasPrefix("zh-hant") || code.hasPrefix("zh-tw") || code.hasPrefix("zh-hk") || code.hasPrefix("zh-mo") {
                return .zhHant
            }
            if code.hasPrefix("zh") {
                return .zhHans
            }
            if code.hasPrefix("ja") {
                return .ja
            }
            if code.hasPrefix("en") {
                return .en
            }
        }
        return .en
    }
}

public enum ResolvedLanguage: String, Sendable, CaseIterable {
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en
    case ja
}

/// Thread-safe runtime localization state & string lookup for instant live language switching.
public enum L10n {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var _currentLanguage: AppLanguage = .system

    public static var currentLanguage: AppLanguage {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _currentLanguage
        }
        set {
            lock.lock()
            _currentLanguage = newValue
            lock.unlock()
        }
    }

    public static var resolved: ResolvedLanguage {
        currentLanguage.resolved
    }

    public static func t(_ key: String, language: ResolvedLanguage? = nil) -> String {
        let lang = language ?? resolved
        if let entry = table[key] {
            return entry[lang] ?? entry[.en] ?? key
        }
        return key
    }

    public static func f(_ key: String, _ args: CVarArg..., language: ResolvedLanguage? = nil) -> String {
        let format = t(key, language: language)
        return String(format: format, arguments: args)
    }

    // MARK: - Complete String Table (zh-Hans, zh-Hant, en, ja)

    private static let table: [String: [ResolvedLanguage: String]] = [
        // Languages
        "lang.system": [
            .zhHans: "跟随系统",
            .zhHant: "跟隨系統",
            .en: "Follow System",
            .ja: "システム設定に従う"
        ],
        "lang.label": [
            .zhHans: "界面语言",
            .zhHant: "介面語言",
            .en: "Language",
            .ja: "表示言語"
        ],
        "lang.hint": [
            .zhHans: "切换后立即生效，无需重启应用",
            .zhHant: "切換後立即生效，無需重啟應用",
            .en: "Takes effect immediately without restarting",
            .ja: "再起動不要で即座に反映されます"
        ],

        // App & Window
        "app.window.title": [
            .zhHans: "AutoWallpaper 壁纸规则管理",
            .zhHant: "AutoWallpaper 桌布規則管理",
            .en: "AutoWallpaper Rules Manager",
            .ja: "AutoWallpaper ルール管理"
        ],
        "tab.rules": [
            .zhHans: "自动规则",
            .zhHant: "自動規則",
            .en: "Rules",
            .ja: "自動ルール"
        ],
        "tab.fallback": [
            .zhHans: "默认壁纸库",
            .zhHant: "預設桌布庫",
            .en: "Default Library",
            .ja: "デフォルト壁紙"
        ],
        "tab.environment": [
            .zhHans: "环境与设置",
            .zhHant: "環境與設定",
            .en: "Environment",
            .ja: "環境と設定"
        ],
        "tab.history": [
            .zhHans: "切换记录",
            .zhHant: "切換記錄",
            .en: "History",
            .ja: "履歴"
        ],

        // Top Bar & Common Actions
        "action.auto.on": [
            .zhHans: "自动切换: 开",
            .zhHant: "自動切換: 開",
            .en: "Auto: On",
            .ja: "自動切替: オン"
        ],
        "action.auto.off": [
            .zhHans: "自动切换: 停",
            .zhHant: "自動切換: 停",
            .en: "Auto: Off",
            .ja: "自動切替: 停止"
        ],
        "action.auto.pause.help": [
            .zhHans: "点击暂停自动切换",
            .zhHant: "點擊暫停自動切換",
            .en: "Click to pause automatic switching",
            .ja: "クリックして自動切替を一時停止"
        ],
        "action.auto.resume.help": [
            .zhHans: "点击开启自动切换",
            .zhHant: "點擊開啟自動切換",
            .en: "Click to enable automatic switching",
            .ja: "クリックして自動切替を有効化"
        ],
        "action.next": [
            .zhHans: "下一张",
            .zhHant: "下一張",
            .en: "Next",
            .ja: "次へ"
        ],
        "action.next.help": [
            .zhHans: "立即切换到下一张壁纸",
            .zhHant: "立即切換到下一張桌布",
            .en: "Switch to the next wallpaper now",
            .ja: "今すぐ次の壁紙に切り替え"
        ],
        "action.evaluate": [
            .zhHans: "立即检测",
            .zhHant: "立即檢測",
            .en: "Check Now",
            .ja: "今すぐ判定"
        ],
        "action.evaluate.help": [
            .zhHans: "立即根据当前环境重新评估规则",
            .zhHant: "立即根據目前環境重新評估規則",
            .en: "Re-evaluate rules for the current environment",
            .ja: "現在の環境でルールを再評価"
        ],
        "action.openManager": [
            .zhHans: "管理规则与壁纸...",
            .zhHant: "管理規則與桌布...",
            .en: "Manage Rules & Wallpapers...",
            .ja: "ルールと壁紙を管理..."
        ],
        "action.quit": [
            .zhHans: "退出",
            .zhHant: "結束",
            .en: "Quit",
            .ja: "終了"
        ],
        "action.addLocal": [
            .zhHans: "添加本地文件",
            .zhHant: "新增本機檔案",
            .en: "Add Local Files",
            .ja: "ファイルを追加"
        ],
        "action.addSystem": [
            .zhHans: "系统自带壁纸",
            .zhHant: "系統內建桌布",
            .en: "macOS Wallpapers",
            .ja: "macOS 標準壁紙"
        ],
        "action.clear": [
            .zhHans: "清空",
            .zhHant: "清空",
            .en: "Clear",
            .ja: "クリア"
        ],
        "action.apply": [
            .zhHans: "应用",
            .zhHant: "套用",
            .en: "Apply",
            .ja: "適用"
        ],
        "action.cancel": [
            .zhHans: "取消",
            .zhHant: "取消",
            .en: "Cancel",
            .ja: "キャンセル"
        ],
        "action.deleteRule.help": [
            .zhHans: "删除此规则",
            .zhHant: "刪除此規則",
            .en: "Delete this rule",
            .ja: "このルールを削除"
        ],
        "action.removeFromList.help": [
            .zhHans: "移出列表",
            .zhHant: "移出列表",
            .en: "Remove from list",
            .ja: "リストから削除"
        ],
        "action.resumeRuleWallpaper": [
            .zhHans: "立即恢复规则壁纸",
            .zhHant: "立即恢復規則桌布",
            .en: "Restore Rule Wallpaper",
            .ja: "ルール壁紙に戻す"
        ],

        // Scaling
        "scaling.fill": [
            .zhHans: "填充屏幕",
            .zhHant: "填滿螢幕",
            .en: "Fill Screen",
            .ja: "画面に合わせる(トリミング)"
        ],
        "scaling.fit": [
            .zhHans: "适应屏幕",
            .zhHant: "符合螢幕",
            .en: "Fit to Screen",
            .ja: "画面に収める"
        ],
        "scaling.stretch": [
            .zhHans: "拉伸填满",
            .zhHant: "延伸填滿",
            .en: "Stretch to Fill",
            .ja: "引き伸ばす"
        ],
        "scaling.center": [
            .zhHans: "居中显示",
            .zhHant: "置中顯示",
            .en: "Center",
            .ja: "中央に配置"
        ],

        // Rotation order
        "rotation.sequential": [
            .zhHans: "顺序轮播",
            .zhHant: "順序輪播",
            .en: "Sequential",
            .ja: "順番"
        ],
        "rotation.random": [
            .zhHans: "随机切换",
            .zhHant: "隨機切換",
            .en: "Random",
            .ja: "ランダム"
        ],

        // Screen target
        "screen.all": [
            .zhHans: "所有显示器",
            .zhHant: "所有顯示器",
            .en: "All Displays",
            .ja: "すべてのディスプレイ"
        ],
        "screen.main": [
            .zhHans: "仅主显示器",
            .zhHant: "僅主顯示器",
            .en: "Main Display Only",
            .ja: "メインディスプレイのみ"
        ],
        "screen.specific": [
            .zhHans: "显示器: %@",
            .zhHant: "顯示器: %@",
            .en: "Display: %@",
            .ja: "ディスプレイ: %@"
        ],

        // Weekdays & Time Summary
        "time.everyday": [
            .zhHans: "每天 %@",
            .zhHant: "每天 %@",
            .en: "Daily %@",
            .ja: "毎日 %@"
        ],
        "time.weekdays": [
            .zhHans: "工作日 %@",
            .zhHant: "工作日 %@",
            .en: "Weekdays %@",
            .ja: "平日 %@"
        ],
        "time.weekends": [
            .zhHans: "周末 %@",
            .zhHant: "週末 %@",
            .en: "Weekends %@",
            .ja: "週末 %@"
        ],
        "time.customDays": [
            .zhHans: "周%@ %@",
            .zhHant: "週%@ %@",
            .en: "%@ %@",
            .ja: "%@ %@"
        ],
        "time.negated": [
            .zhHans: "非 %@",
            .zhHant: "非 %@",
            .en: "Outside %@",
            .ja: "%@ 以外"
        ],
        "day.1": [.zhHans: "日", .zhHant: "日", .en: "Sun", .ja: "日"],
        "day.2": [.zhHans: "一", .zhHant: "一", .en: "Mon", .ja: "月"],
        "day.3": [.zhHans: "二", .zhHant: "二", .en: "Tue", .ja: "火"],
        "day.4": [.zhHans: "三", .zhHant: "三", .en: "Wed", .ja: "水"],
        "day.5": [.zhHans: "四", .zhHant: "四", .en: "Thu", .ja: "木"],
        "day.6": [.zhHans: "五", .zhHant: "五", .en: "Fri", .ja: "金"],
        "day.7": [.zhHans: "六", .zhHant: "六", .en: "Sat", .ja: "土"],
        "day.sep": [.zhHans: "、", .zhHant: "、", .en: ", ", .ja: "・"],

        // Location modes & summary
        "loc.mode.radius": [
            .zhHans: "坐标半径围栏",
            .zhHant: "座標半徑圍欄",
            .en: "Coordinate Geofence",
            .ja: "座標ジオフェンス"
        ],
        "loc.mode.keyword": [
            .zhHans: "地址/城市关键词",
            .zhHant: "地址/城市關鍵字",
            .en: "Address / City Keyword",
            .ja: "住所・都市キーワード"
        ],
        "loc.defaultLabel": [
            .zhHans: "我的位置",
            .zhHant: "我的位置",
            .en: "My Location",
            .ja: "現在地"
        ],
        "loc.radiusSummary": [
            .zhHans: "%@ (半径 %@)",
            .zhHant: "%@ (半徑 %@)",
            .en: "%@ (within %@)",
            .ja: "%@ (半径 %@)"
        ],
        "loc.radiusOutsideSummary": [
            .zhHans: "离开 %@ (超出 %@)",
            .zhHant: "離開 %@ (超出 %@)",
            .en: "Outside %@ (> %@)",
            .ja: "%@ の外 (%@ 超)"
        ],
        "loc.noCoord": [
            .zhHans: "未设置坐标",
            .zhHant: "未設定座標",
            .en: "No coordinates set",
            .ja: "座標未設定"
        ],
        "loc.noKeyword": [
            .zhHans: "未设置地址关键词",
            .zhHant: "未設定地址關鍵字",
            .en: "No address keyword set",
            .ja: "キーワード未設定"
        ],
        "loc.keywordSummary": [
            .zhHans: "地址包含「%@」",
            .zhHant: "地址包含「%@」",
            .en: "Address contains \"%@\"",
            .ja: "住所に「%@」を含む"
        ],
        "loc.keywordExcludeSummary": [
            .zhHans: "地址不包含「%@」",
            .zhHant: "地址不包含「%@」",
            .en: "Address excludes \"%@\"",
            .ja: "住所に「%@」を含まない"
        ],

        // Appearance & Power
        "appearance.light": [.zhHans: "浅色模式", .zhHant: "淺色模式", .en: "Light Mode", .ja: "ライトモード"],
        "appearance.dark": [.zhHans: "深色模式", .zhHant: "深色模式", .en: "Dark Mode", .ja: "ダークモード"],
        "power.ac": [.zhHans: "接通电源", .zhHant: "接通電源", .en: "AC Power", .ja: "電源接続中"],
        "power.battery": [.zhHans: "电池供电", .zhHant: "電池供電", .en: "Battery", .ja: "バッテリー駆動"],

        // Match logic & conditions summary
        "logic.all": [.zhHans: "满足全部", .zhHant: "符合全部", .en: "Match All", .ja: "すべて一致"],
        "logic.any": [.zhHans: "满足任一", .zhHant: "符合任一", .en: "Match Any", .ja: "いずれか一致"],
        "logic.none": [.zhHans: "均不满足", .zhHant: "均不符合", .en: "Match None", .ja: "いずれも不一致"],
        "cond.time": [.zhHans: "时间: %@", .zhHant: "時間: %@", .en: "Time: %@", .ja: "時間: %@"],
        "cond.location": [.zhHans: "地址: %@", .zhHant: "地址: %@", .en: "Location: %@", .ja: "場所: %@"],
        "cond.appearance": [.zhHans: "外观: %@", .zhHant: "外觀: %@", .en: "Appearance: %@", .ja: "外観: %@"],
        "cond.power": [.zhHans: "电源: %@", .zhHant: "電源: %@", .en: "Power: %@", .ja: "電源: %@"],
        "cond.none": [
            .zhHans: "无条件限制（始终生效）",
            .zhHant: "無條件限制（始終生效）",
            .en: "No conditions (always active)",
            .ja: "条件なし（常に有効）"
        ],
        "cond.join.all": [.zhHans: " 且 ", .zhHant: " 且 ", .en: " AND ", .ja: " かつ "],
        "cond.join.any": [.zhHans: " 或 ", .zhHant: " 或 ", .en: " OR ", .ja: " または "],
        "cond.join.noneWrapper": [
            .zhHans: "不满足（%@）",
            .zhHant: "不符合（%@）",
            .en: "NOT (%@)",
            .ja: "該当しない（%@）"
        ],

        // Negation controls
        "negate.time.inside": [.zhHans: "在时段内", .zhHant: "在時段內", .en: "Inside", .ja: "範囲内"],
        "negate.time.outside": [.zhHans: "在时段外", .zhHant: "在時段外", .en: "Outside", .ja: "範囲外"],
        "negate.loc.inside": [.zhHans: "范围内", .zhHant: "範圍內", .en: "Inside", .ja: "範囲内"],
        "negate.loc.outside": [.zhHans: "范围外", .zhHant: "範圍外", .en: "Outside", .ja: "範囲外"],
        "negate.loc.contains": [.zhHans: "包含", .zhHant: "包含", .en: "Contains", .ja: "含む"],
        "negate.loc.excludes": [.zhHans: "不包含", .zhHant: "不包含", .en: "Excludes", .ja: "含まない"],

        // Starter rules
        "starter.dayWork": [.zhHans: "白天工作时段", .zhHant: "白天工作時段", .en: "Daytime Work", .ja: "日中の作業時間"],
        "starter.nightCare": [.zhHans: "夜间护眼模式", .zhHant: "夜間護眼模式", .en: "Night & Dark Mode", .ja: "夜間・ダークモード"],

        // Location Auth & Errors
        "locAuth.notDetermined": [.zhHans: "未请求权限", .zhHant: "未請求權限", .en: "Not Requested", .ja: "未リクエスト"],
        "locAuth.authorized": [.zhHans: "已授权", .zhHant: "已授權", .en: "Authorized", .ja: "許可済み"],
        "locAuth.denied": [
            .zhHans: "已拒绝（请在系统设置开启定位）",
            .zhHant: "已拒絕（請在系統設定開啟定位）",
            .en: "Denied (Enable in System Settings)",
            .ja: "拒否済み（システム設定で許可してください）"
        ],
        "locAuth.restricted": [.zhHans: "受限", .zhHant: "受限", .en: "Restricted", .ja: "制限あり"],
        "locErr.noPermission": [
            .zhHans: "未获得系统定位权限，可在系统设置 > 隐私与安全性 > 定位服务 中开启，或使用模拟地址。",
            .zhHant: "未獲得系統定位權限，可在系統設定 > 隱私權與安全性 > 定位服務 中開啟，或使用模擬地址。",
            .en: "Location permission not granted. Enable it in System Settings > Privacy & Security > Location Services, or use a simulated location.",
            .ja: "位置情報の権限がありません。「システム設定 > プライバシーとセキュリティ > 位置情報サービス」で許可するか、手動位置指定を使用してください。"
        ],
        "locErr.emptyQuery": [.zhHans: "请输入地址名称", .zhHant: "請輸入地址名稱", .en: "Please enter an address", .ja: "住所を入力してください"],
        "locErr.notFound": [.zhHans: "未找到该地址", .zhHant: "找不到該地址", .en: "Address not found", .ja: "住所が見つかりませんでした"],
        "locErr.failed": [.zhHans: "定位获取失败: %@", .zhHant: "定位取得失敗: %@", .en: "Location error: %@", .ja: "位置情報の取得に失敗: %@"],

        // Wallpaper apply errors
        "applyErr.notFound": [.zhHans: "壁纸文件不存在: %@", .zhHant: "桌布檔案不存在: %@", .en: "Wallpaper file not found: %@", .ja: "壁紙ファイルが存在しません: %@"],
        "applyErr.noScreen": [.zhHans: "未找到目标显示器", .zhHant: "找不到目標顯示器", .en: "No target display found", .ja: "対象ディスプレイが見つかりません"],
        "applyErr.failed": [.zhHans: "设置壁纸失败: %@", .zhHant: "設定桌布失敗: %@", .en: "Failed to set wallpaper: %@", .ja: "壁紙の設定に失敗しました: %@"],

        // Scheduler status & reasons
        "status.ready": [.zhHans: "就绪", .zhHant: "就緒", .en: "Ready", .ja: "準備完了"],
        "status.noRule": [.zhHans: "未匹配规则", .zhHant: "未符合規則", .en: "No Matching Rule", .ja: "一致するルールなし"],
        "status.defaultLib": [.zhHans: "默认壁纸库", .zhHant: "預設桌布庫", .en: "Default Library", .ja: "デフォルト壁紙"],
        "status.paused": [.zhHans: "自动切换已暂停", .zhHant: "自動切換已暫停", .en: "Automatic switching paused", .ja: "自動切替は一時停止中"],
        "status.activeRule": [.zhHans: "当前生效规则: %@", .zhHant: "目前生效規則: %@", .en: "Active rule: %@", .ja: "適用中のルール: %@"],
        "status.activeFallback": [.zhHans: "当前生效: 默认壁纸库", .zhHant: "目前生效: 預設桌布庫", .en: "Active: Default Library", .ja: "適用中: デフォルト壁紙"],
        "status.noWallpapers": [
            .zhHans: "当前无匹配规则（请为规则或默认库添加壁纸）",
            .zhHant: "目前無符合規則（請為規則或預設庫新增桌布）",
            .en: "No matching rule (add wallpapers to a rule or the Default Library)",
            .ja: "一致するルールがありません（ルールまたはデフォルトに壁紙を追加してください）"
        ],
        "status.switched": [.zhHans: "[%@] 已切换: %@", .zhHant: "[%@] 已切換: %@", .en: "[%@] Switched to: %@", .ja: "[%@] 切替完了: %@"],
        "status.manualSwitched": [.zhHans: "已切换壁纸: %@", .zhHant: "已切換桌布: %@", .en: "Applied wallpaper: %@", .ja: "壁紙を適用: %@"],
        "status.saveFailed": [.zhHans: "保存配置失败: %@", .zhHant: "儲存設定失敗: %@", .en: "Failed to save config: %@", .ja: "設定の保存に失敗: %@"],
        "status.loginItemHint": [
            .zhHans: "开机自启设置提示：需从 .app 应用包运行（%@）",
            .zhHant: "開機自啟設定提示：需從 .app 應用套件執行（%@）",
            .en: "Launch at login requires running from the .app bundle (%@)",
            .ja: "ログイン時起動は .app バンドルからの実行が必要です（%@）"
        ],
        "status.externalModified": [
            .zhHans: "壁纸已在系统设置中被外部修改（%@），已跳过本轮轮播，将在下次规则切换时自动恢复",
            .zhHant: "桌布已在系統設定中被外部修改（%@），已略過本輪輪播，將在下次規則切換時自動恢復",
            .en: "Wallpaper changed externally (%@). Skipping rotation for this rule until the next rule change.",
            .ja: "システム設定などで壁紙が外部変更されました（%@）。次のルール切替まで自動ローテーションをスキップします。"
        ],
        "reason.startup": [.zhHans: "启动检查", .zhHant: "啟動檢查", .en: "Startup check", .ja: "起動時チェック"],
        "reason.timer": [.zhHans: "定时检查", .zhHant: "定時檢查", .en: "Scheduled check", .ja: "定期チェック"],
        "reason.configUpdate": [.zhHans: "配置更新", .zhHant: "設定更新", .en: "Config updated", .ja: "設定更新"],
        "reason.appearance": [.zhHans: "系统外观切换为%@", .zhHant: "系統外觀切換為%@", .en: "Appearance changed to %@", .ja: "外観が%@に変更"],
        "reason.power": [.zhHans: "电源状态切换为%@", .zhHant: "電源狀態切換為%@", .en: "Power changed to %@", .ja: "電源が%@に変更"],
        "reason.location": [.zhHans: "位置更新", .zhHant: "位置更新", .en: "Location updated", .ja: "位置情報更新"],
        "reason.wake": [.zhHans: "系统唤醒", .zhHant: "系統喚醒", .en: "System woke up", .ja: "スリープ解除"],
        "reason.screen": [.zhHans: "显示器配置变化", .zhHant: "顯示器設定變化", .en: "Display configuration changed", .ja: "ディスプレイ構成変更"],
        "reason.appFocus": [.zhHans: "应用聚焦检查", .zhHant: "應用聚焦檢查", .en: "App focus check", .ja: "アプリ復帰チェック"],
        "reason.manualApply": [.zhHans: "手动应用", .zhHant: "手動套用", .en: "Manual apply", .ja: "手動適用"],
        "reason.manualNext": [.zhHans: "手动切换下一张", .zhHant: "手動切換下一張", .en: "Manual next", .ja: "手動で次へ"],
        "reason.manualRefresh": [.zhHans: "手动检测", .zhHant: "手動檢測", .en: "Manual check", .ja: "手動チェック"],
        "reason.menuBarRefresh": [.zhHans: "菜单栏刷新", .zhHant: "選單列重新整理", .en: "Menu bar refresh", .ja: "メニューバー更新"],
        "reason.resumeExternal": [.zhHans: "恢复规则壁纸", .zhHant: "恢復規則桌布", .en: "Restored rule wallpaper", .ja: "ルール壁紙に復元"],
        "reason.ruleMatch": [.zhHans: "匹配规则(%@)", .zhHant: "符合規則(%@)", .en: "Matched rule (%@)", .ja: "ルール一致 (%@)"],
        "reason.interval": [.zhHans: "定时轮播", .zhHant: "定時輪播", .en: "Scheduled rotation", .ja: "定期ローテーション"],
        "reason.fallbackInterval": [.zhHans: "默认壁纸定时轮播", .zhHant: "預設桌布定時輪播", .en: "Default library rotation", .ja: "デフォルト定期ローテーション"],
        "reason.externalChange": [
            .zhHans: "检测到系统壁纸被外部修改，保留当前壁纸直至下次规则切换",
            .zhHant: "偵測到系統桌布被外部修改，保留目前桌布直至下次規則切換",
            .en: "External wallpaper change detected; preserving until next rule switch",
            .ja: "外部での壁紙変更を検出。次のルール切替まで維持します"
        ],
        "history.externalRuleName": [.zhHans: "系统外部修改", .zhHant: "系統外部修改", .en: "External Change", .ja: "外部変更"],
        "history.manualLabel": [.zhHans: "手动选择", .zhHant: "手動選擇", .en: "Manual", .ja: "手動選択"],
        "unknown.wallpaper": [.zhHans: "未知壁纸", .zhHant: "未知桌布", .en: "Unknown wallpaper", .ja: "不明な壁紙"],

        // System Wallpaper Categories
        "sysCat.builtIn": [.zhHans: "系统内置", .zhHant: "系統內建", .en: "Built-in", .ja: "内蔵"],
        "sysCat.dynamic": [.zhHans: "动态与更多", .zhHant: "動態與更多", .en: "Dynamic & More", .ja: "ダイナミック等"],
        "sysCat.solid": [.zhHans: "系统纯色", .zhHant: "系統純色", .en: "Solid Colors", .ja: "ソリッドカラー"],

        // Menu Bar UI
        "menu.externalKept": [.zhHans: "系统外部修改（已保留）", .zhHant: "系統外部修改（已保留）", .en: "External Change (Kept)", .ja: "外部変更（維持中）"],
        "menu.noWallpaper": [
            .zhHans: "尚未选择壁纸，打开管理窗口添加规则和壁纸",
            .zhHant: "尚未選擇桌布，開啟管理視窗新增規則與桌布",
            .en: "No wallpaper selected. Open Manager to add rules and wallpapers.",
            .ja: "壁紙が未選択です。管理画面からルールと壁紙を追加してください。"
        ],
        "menu.externalNotice": [
            .zhHans: "检测到壁纸在系统设置中被修改，已跳过本轮轮播，将在下次切换规则时自动恢复。",
            .zhHant: "偵測到桌布在系統設定中被修改，已略過本輪輪播，將在下次切換規則時自動恢復。",
            .en: "External wallpaper change detected. Skipping rotation until the next rule change.",
            .ja: "システム設定での壁紙変更を検出しました。次のルール切替までローテーションをスキップします。"
        ],

        // Manager Window UI
        "banner.externalTitle": [
            .zhHans: "当前壁纸已被系统设置或其他应用外部修改（%@）",
            .zhHant: "目前桌布已被系統設定或其他應用外部修改（%@）",
            .en: "Wallpaper was changed externally (%@)",
            .ja: "壁紙がシステム設定または他のアプリで変更されました（%@）"
        ],
        "banner.externalSubtitle": [
            .zhHans: "已保留您的手动壁纸并跳过当前规则的自动轮播，将在下次命中新规则时自动恢复。",
            .zhHant: "已保留您的手動桌布並略過目前規則的自動輪播，將在下次符合新規則時自動恢復。",
            .en: "Your manual wallpaper is preserved and current rule rotation is paused until the next rule matches.",
            .ja: "手動設定された壁紙を維持し、次のルールに一致するまで現在のローテーションを一時停止しています。"
        ],
        "footer.externalActive": [
            .zhHans: "外部修改中（当前规则: %@）",
            .zhHant: "外部修改中（目前規則: %@）",
            .en: "External Override (Rule: %@)",
            .ja: "外部変更中（現在のルール: %@）"
        ],
        "footer.active": [
            .zhHans: "当前生效: %@",
            .zhHant: "目前生效: %@",
            .en: "Active: %@",
            .ja: "適用中: %@"
        ],
        "rules.priorityHeader": [.zhHans: "规则优先级（自上而下）", .zhHant: "規則優先級（由上而下）", .en: "Priority (Top to Bottom)", .ja: "優先度（上から順に適用）"],
        "rules.add.help": [.zhHans: "新增规则", .zhHant: "新增規則", .en: "Add Rule", .ja: "ルールを追加"],
        "rules.unnamed": [.zhHans: "未命名规则", .zhHant: "未命名規則", .en: "Untitled Rule", .ja: "名称未設定ルール"],
        "rules.newName": [.zhHans: "新规则 %d", .zhHant: "新規則 %d", .en: "New Rule %d", .ja: "新しいルール %d"],
        "rules.wallpaperCount": [.zhHans: "%d 张壁纸", .zhHant: "%d 張桌布", .en: "%d wallpapers", .ja: "%d 枚の壁紙"],
        "rules.disabled": [.zhHans: "已禁用", .zhHant: "已停用", .en: "Disabled", .ja: "無効"],
        "rules.activeDot.help": [.zhHans: "当前生效", .zhHant: "目前生效", .en: "Currently active", .ja: "適用中"],
        "rules.matchedDot.help": [.zhHans: "条件匹配", .zhHant: "條件符合", .en: "Conditions matched", .ja: "条件一致"],
        "rules.emptyPrompt": [
            .zhHans: "选择左侧规则进行编辑，或点击 + 创建新规则",
            .zhHant: "選擇左側規則進行編輯，或點擊 + 建立新規則",
            .en: "Select a rule on the left to edit, or click + to create one",
            .ja: "左のルールを選択して編集するか、+ で新規作成してください"
        ],
        "rules.createNew": [.zhHans: "新建规则", .zhHant: "建立規則", .en: "New Rule", .ja: "新規ルール"],

        // Rule Editor UI
        "editor.ruleNamePlaceholder": [.zhHans: "规则名称", .zhHant: "規則名稱", .en: "Rule Name", .ja: "ルール名"],
        "editor.enabled": [.zhHans: "启用", .zhHant: "啟用", .en: "Enabled", .ja: "有効"],
        "editor.matchedBadge": [.zhHans: "当前条件已匹配", .zhHant: "目前條件已符合", .en: "Currently Matched", .ja: "現在一致中"],
        "editor.unmatchedBadge": [.zhHans: "当前未匹配", .zhHant: "目前未符合", .en: "Not Matched", .ja: "不一致"],
        "editor.disabledBadge": [.zhHans: "规则已禁用", .zhHant: "規則已停用", .en: "Rule Disabled", .ja: "ルール無効"],
        "editor.section.conditions": [.zhHans: "触发条件", .zhHant: "觸發條件", .en: "Conditions", .ja: "トリガー条件"],
        "editor.matchLogic": [.zhHans: "匹配逻辑", .zhHant: "符合邏輯", .en: "Match Logic", .ja: "一致条件"],
        "editor.cond.time": [.zhHans: "时间条件", .zhHant: "時間條件", .en: "Time of Day", .ja: "時間帯"],
        "editor.time.start": [.zhHans: "开始", .zhHant: "開始", .en: "From", .ja: "開始"],
        "editor.time.to": [.zhHans: "至", .zhHant: "至", .en: "to", .ja: "〜"],
        "editor.time.end": [.zhHans: "结束", .zhHant: "結束", .en: "End", .ja: "終了"],
        "editor.time.overnight": [.zhHans: "跨午夜时段", .zhHant: "跨午夜時段", .en: "Overnight", .ja: "日付跨ぎ"],
        "editor.time.repeat": [.zhHans: "重复", .zhHant: "重複", .en: "Repeat", .ja: "曜日"],
        "editor.time.quickPreset": [.zhHans: "快捷选择", .zhHant: "快速選擇", .en: "Presets", .ja: "プリセット"],
        "editor.preset.daily": [.zhHans: "每天", .zhHant: "每天", .en: "Daily", .ja: "毎日"],
        "editor.preset.weekdays": [.zhHans: "工作日", .zhHant: "工作日", .en: "Weekdays", .ja: "平日"],
        "editor.preset.weekends": [.zhHans: "周末", .zhHant: "週末", .en: "Weekends", .ja: "週末"],
        "editor.cond.location": [.zhHans: "地址 / 地理位置条件", .zhHant: "地址 / 地理位置條件", .en: "Address / Location", .ja: "住所・位置情報"],
        "editor.loc.keywordPlaceholder": [
            .zhHans: "输入城市、区域或街道关键词（如：上海、海淀区）",
            .zhHant: "輸入城市、區域或街道關鍵字（如：台北、信義區）",
            .en: "Enter city, district, or street keyword (e.g. San Francisco)",
            .ja: "都市・区・地域キーワードを入力（例：東京、渋谷区）"
        ],
        "editor.loc.fillCurrent": [.zhHans: "填入当前地址", .zhHant: "填入目前地址", .en: "Use Current Address", .ja: "現在地を入力"],
        "editor.loc.placeName": [.zhHans: "地点名称", .zhHant: "地點名稱", .en: "Label", .ja: "場所名"],
        "editor.loc.placeNamePlaceholder": [.zhHans: "例如：公司、家", .zhHant: "例如：公司、家", .en: "e.g. Office, Home", .ja: "例：職場、自宅"],
        "editor.loc.addressGeocode": [.zhHans: "地址解析", .zhHant: "地址解析", .en: "Lookup", .ja: "住所検索"],
        "editor.loc.searchPlaceholder": [.zhHans: "搜索地址并自动解析坐标...", .zhHant: "搜尋地址並自動解析座標...", .en: "Search address for coordinates...", .ja: "住所を検索して座標を取得..."],
        "editor.loc.parse": [.zhHans: "解析", .zhHant: "解析", .en: "Lookup", .ja: "取得"],
        "editor.loc.currentPos": [.zhHans: "当前位置", .zhHant: "目前位置", .en: "Current", .ja: "現在地"],
        "editor.loc.coords": [.zhHans: "经纬度", .zhHant: "經緯度", .en: "Coords", .ja: "緯度・経度"],
        "editor.loc.lat": [.zhHans: "纬", .zhHant: "緯", .en: "Lat", .ja: "緯度"],
        "editor.loc.lng": [.zhHans: "经", .zhHant: "經", .en: "Lng", .ja: "経度"],
        "editor.loc.radius": [.zhHans: "围栏半径", .zhHant: "圍欄半徑", .en: "Radius", .ja: "半径"],
        "editor.loc.meters": [.zhHans: "米", .zhHant: "公尺", .en: "m", .ja: "m"],
        "editor.loc.usedCurrentCoord": [.zhHans: "已使用当前坐标: %@", .zhHant: "已使用目前座標: %@", .en: "Using current coordinates: %@", .ja: "現在座標を設定: %@"],
        "editor.loc.fetchingCurrent": [.zhHans: "正在获取当前定位...", .zhHant: "正在取得目前定位...", .en: "Fetching current location...", .ja: "現在地を取得中..."],
        "editor.loc.geocodeSuccess": [.zhHans: "解析成功: %@ (%@)", .zhHant: "解析成功: %@ (%@)", .en: "Found: %@ (%@)", .ja: "取得成功: %@ (%@)"],
        "editor.loc.geocodeFailed": [.zhHans: "解析失败: %@", .zhHant: "解析失敗: %@", .en: "Lookup failed: %@", .ja: "取得失敗: %@"],
        "editor.cond.appearance": [.zhHans: "系统外观", .zhHant: "系統外觀", .en: "Appearance", .ja: "外観モード"],
        "editor.cond.power": [.zhHans: "电源状态", .zhHant: "電源狀態", .en: "Power Source", .ja: "電源状態"],
        "editor.section.playback": [.zhHans: "切换与显示设置", .zhHant: "切換與顯示設定", .en: "Playback & Display", .ja: "切替と表示設定"],
        "editor.playback.order": [.zhHans: "轮播顺序", .zhHant: "輪播順序", .en: "Order", .ja: "再生順"],
        "editor.playback.interval": [.zhHans: "轮播间隔", .zhHant: "輪播間隔", .en: "Interval", .ja: "切替間隔"],
        "editor.playback.intervalHint": [
            .zhHans: "分钟（0 = 仅规则匹配时切换）",
            .zhHant: "分鐘（0 = 僅規則符合時切換）",
            .en: "min (0 = switch only on rule match)",
            .ja: "分（0 = ルール一致時のみ切替）"
        ],
        "editor.playback.scaling": [.zhHans: "缩放填充", .zhHant: "縮放填滿", .en: "Scaling", .ja: "表示方法"],
        "editor.playback.screen": [.zhHans: "目标屏幕", .zhHant: "目標螢幕", .en: "Display", .ja: "対象画面"],
        "editor.section.wallpapers": [.zhHans: "壁纸列表", .zhHant: "桌布列表", .en: "Wallpapers", .ja: "壁紙リスト"],
        "editor.wallpapers.selectedCount": [.zhHans: "已选 %d 张", .zhHant: "已選 %d 張", .en: "%d selected", .ja: "%d 枚選択済み"],
        "editor.wallpapers.dropHint": [
            .zhHans: "拖入多张壁纸图片或文件夹，或点击上方按钮选择",
            .zhHant: "拖入多張桌布圖片或資料夾，或點擊上方按鈕選擇",
            .en: "Drop wallpaper images or folders here, or use the buttons above",
            .ja: "壁紙画像やフォルダをドラッグ＆ドロップするか、上のボタンから追加"
        ],
        "editor.badge.current": [.zhHans: "当前", .zhHant: "目前", .en: "Current", .ja: "現在"],
        "editor.badge.missing": [.zhHans: "文件缺失", .zhHant: "檔案遺失", .en: "Missing", .ja: "ファイルなし"],

        // Fallback Tab
        "fallback.desc": [
            .zhHans: "当没有任何自动规则匹配时，程序会使用默认壁纸库中的图片进行轮播。",
            .zhHant: "當沒有任何自動規則符合時，程式會使用預設桌布庫中的圖片進行輪播。",
            .en: "When no rule matches, AutoWallpaper falls back to rotating wallpapers from the Default Library.",
            .ja: "どの自動ルールにも一致しない場合、デフォルト壁紙ライブラリからローテーションします。"
        ],
        "fallback.settingsTitle": [.zhHans: "默认轮播设置", .zhHant: "預設輪播設定", .en: "Default Rotation Settings", .ja: "デフォルト切替設定"],
        "fallback.intervalHint": [
            .zhHans: "分钟（0 = 不自动定时轮播）",
            .zhHant: "分鐘（0 = 不自動定時輪播）",
            .en: "min (0 = no timed rotation)",
            .ja: "分（0 = 定期ローテーションなし）"
        ],
        "fallback.listTitle": [.zhHans: "默认壁纸列表（%d 张）", .zhHant: "預設桌布列表（%d 張）", .en: "Default Wallpapers (%d)", .ja: "デフォルト壁紙（%d 枚）"],
        "fallback.dropHint": [
            .zhHans: "拖拽图片或文件夹到此处添加默认壁纸",
            .zhHant: "拖曳圖片或資料夾到此處新增預設桌布",
            .en: "Drop images or folders here to add default wallpapers",
            .ja: "画像やフォルダをここにドロップして追加"
        ],

        // Environment & Settings Tab
        "env.section.live": [.zhHans: "当前实时环境状态", .zhHant: "目前即時環境狀態", .en: "Live Environment Status", .ja: "現在の環境ステータス"],
        "env.time": [.zhHans: "当前时间", .zhHant: "目前時間", .en: "Current Time", .ja: "現在時刻"],
        "env.appearance": [.zhHans: "系统外观", .zhHant: "系統外觀", .en: "Appearance", .ja: "外観モード"],
        "env.power": [.zhHans: "电源状态", .zhHant: "電源狀態", .en: "Power Source", .ja: "電源状態"],
        "env.locationAuth": [.zhHans: "定位权限", .zhHant: "定位權限", .en: "Location Access", .ja: "位置情報権限"],
        "env.requestLocation": [.zhHans: "授权 / 刷新系统定位", .zhHant: "授權 / 重新整理定位", .en: "Request / Refresh Location", .ja: "位置情報を許可 / 更新"],
        "env.address": [.zhHans: "当前地址", .zhHant: "目前地址", .en: "Current Address", .ja: "現在の住所"],
        "env.noAddress": [.zhHans: "尚未获取到地址", .zhHant: "尚未取得地址", .en: "No address available yet", .ja: "住所未取得"],
        "env.coordsPrefix": [.zhHans: "坐标: %@", .zhHant: "座標: %@", .en: "Coords: %@", .ja: "座標: %@"],
        "env.section.sim": [
            .zhHans: "手动指定 / 模拟位置（便于测试地址规则或无定位权限时使用）",
            .zhHant: "手動指定 / 模擬位置（便於測試地址規則或無定位權限時使用）",
            .en: "Manual / Simulated Location (for testing or without Location Services)",
            .ja: "手動・シミュレーション位置（ルールテストや位置情報オフ時に便利）"
        ],
        "env.sim.toggle": [.zhHans: "启用手动/模拟位置覆盖", .zhHant: "啟用手動/模擬位置覆蓋", .en: "Enable manual / simulated location override", .ja: "手動・シミュレーション位置の上書きを有効化"],
        "env.sim.placeholder": [
            .zhHans: "输入地址/城市（如：上海市浦东新区 / 北京市朝阳区）",
            .zhHant: "輸入地址/城市（如：台北市信義區 / 新北市）",
            .en: "Enter address or city (e.g. Cupertino, CA / Tokyo)",
            .ja: "住所・都市を入力（例：東京都渋谷区 / 大阪市）"
        ],
        "env.sim.lookup": [.zhHans: "解析坐标", .zhHant: "解析座標", .en: "Lookup Coords", .ja: "座標を取得"],
        "env.sim.currentCoords": [.zhHans: "当前模拟坐标: %@", .zhHant: "目前模擬座標: %@", .en: "Simulated coordinates: %@", .ja: "現在の指定座標: %@"],
        "env.sim.updated": [.zhHans: "已更新模拟位置与坐标: %@", .zhHant: "已更新模擬位置與座標: %@", .en: "Updated simulated location: %@", .ja: "指定位置と座標を更新: %@"],
        "env.section.app": [.zhHans: "应用与轻量运行设置", .zhHant: "應用與輕量執行設定", .en: "App & General Settings", .ja: "アプリと一般設定"],
        "env.checkInterval": [.zhHans: "定时检测间隔", .zhHant: "定時檢測間隔", .en: "Check Interval", .ja: "チェック間隔"],
        "env.checkIntervalUnit": [
            .zhHans: "秒（外观与电源变化会实时触发）",
            .zhHant: "秒（外觀與電源變化會即時觸發）",
            .en: "sec (appearance & power changes trigger immediately)",
            .ja: "秒（外観と電源の変化は即時反応します）"
        ],
        "env.launchAtLogin": [.zhHans: "登录 macOS 时自动启动", .zhHant: "登入 macOS 時自動啟動", .en: "Launch at macOS login", .ja: "macOS ログイン時に自動起動"],
        "env.revealConfig": [.zhHans: "在 Finder 中显示配置文件", .zhHant: "在 Finder 中顯示設定檔", .en: "Reveal Config File in Finder", .ja: "設定ファイルを Finder で表示"],

        // History Tab
        "history.header": [.zhHans: "最近切换记录（最多保留 100 条）", .zhHant: "最近切換記錄（最多保留 100 筆）", .en: "Recent Switch History (up to 100 entries)", .ja: "最近の切替履歴（最大100件）"],
        "history.clear": [.zhHans: "清空记录", .zhHant: "清空記錄", .en: "Clear History", .ja: "履歴を消去"],
        "history.empty": [.zhHans: "暂无壁纸切换记录", .zhHant: "尚無桌布切換記錄", .en: "No wallpaper switches recorded yet", .ja: "まだ壁紙の切替履歴がありません"],

        // System Wallpaper Picker Sheet
        "sysPicker.title": [.zhHans: "选择 macOS 系统自带壁纸", .zhHant: "選擇 macOS 系統內建桌布", .en: "Choose macOS Built-in Wallpapers", .ja: "macOS 標準壁紙を選択"],
        "sysPicker.totalCount": [.zhHans: "共找到 %d 张系统壁纸", .zhHant: "共找到 %d 張系統桌布", .en: "%d system wallpapers found", .ja: "%d 枚のシステム壁紙"],
        "sysPicker.all": [.zhHans: "全部", .zhHant: "全部", .en: "All", .ja: "すべて"],
        "sysPicker.searchPlaceholder": [.zhHans: "搜索壁纸名称...", .zhHant: "搜尋桌布名稱...", .en: "Search wallpapers...", .ja: "壁紙を検索..."],
        "sysPicker.scanning": [.zhHans: "正在扫描 macOS 系统壁纸...", .zhHant: "正在掃描 macOS 系統桌布...", .en: "Scanning macOS wallpapers...", .ja: "システム壁紙をスキャン中..."],
        "sysPicker.empty": [.zhHans: "当前筛选条件下没有匹配的系统壁纸", .zhHant: "目前篩選條件下沒有符合的系統桌布", .en: "No matching system wallpapers", .ja: "一致するシステム壁紙がありません"],
        "sysPicker.selectedCount": [.zhHans: "已选择 %d 张新壁纸", .zhHant: "已選擇 %d 張新桌布", .en: "%d new wallpaper(s) selected", .ja: "%d 枚の新しい壁紙を選択中"],
        "sysPicker.footnote": [
            .zhHans: "「系统内置」与「系统纯色」为本地高清文件；「动态与更多」调用系统动态壁纸资源。",
            .zhHant: "「系統內建」與「系統純色」為本機高畫質檔案；「動態與更多」呼叫系統動態桌布資源。",
            .en: "\"Built-in\" & \"Solid Colors\" are local files; \"Dynamic & More\" uses macOS dynamic desktop assets.",
            .ja: "「内蔵」と「ソリッドカラー」はローカル高解像度ファイル、「ダイナミック等」はシステム資産を使用します。"
        ],
        "sysPicker.selectAll": [.zhHans: "全选当前", .zhHant: "全選目前", .en: "Select All", .ja: "すべて選択"],
        "sysPicker.deselectAll": [.zhHans: "取消选择", .zhHant: "取消選擇", .en: "Deselect", .ja: "選択解除"],
        "sysPicker.addSelected": [.zhHans: "添加所选 (%d)", .zhHant: "新增所選 (%d)", .en: "Add Selected (%d)", .ja: "選択を追加 (%d)"],
        "sysPicker.badge.added": [.zhHans: "已添加", .zhHant: "已新增", .en: "Added", .ja: "追加済み"],
        "sysPicker.badge.dynamic": [.zhHans: "动态", .zhHant: "動態", .en: "Dynamic", .ja: "動的"],

        // File Picker Panel
        "filePicker.title": [
            .zhHans: "选择壁纸图片或包含壁纸的文件夹",
            .zhHant: "選擇桌布圖片或包含桌布的資料夾",
            .en: "Select wallpaper images or folders",
            .ja: "壁紙画像またはフォルダを選択"
        ],
        "filePicker.prompt": [.zhHans: "添加壁纸", .zhHant: "新增桌布", .en: "Add Wallpapers", .ja: "壁紙を追加"],

        // Graphical Map Location Picker
        "mapPicker.openButton": [.zhHans: "在地图中选择", .zhHant: "在地圖中選擇", .en: "Pick on Map", .ja: "地図で選択"],
        "mapPicker.title": [.zhHans: "在地图中选择地址", .zhHant: "在地圖中選擇地址", .en: "Select Location on Map", .ja: "地図上で場所を選択"],
        "mapPicker.searchPlaceholder": [
            .zhHans: "搜索地点、城市或街道，或直接点击地图选点...",
            .zhHant: "搜尋地點、城市或街道，或直接點擊地圖選點...",
            .en: "Search place, city, or address, or click anywhere on the map...",
            .ja: "場所・都市・住所を検索、または地図をクリックして指定..."
        ],
        "mapPicker.searchAction": [.zhHans: "搜索", .zhHant: "搜尋", .en: "Search", .ja: "検索"],
        "mapPicker.myLocation": [.zhHans: "我的位置", .zhHant: "我的位置", .en: "My Location", .ja: "現在地"],
        "mapPicker.clickHint": [
            .zhHans: "点击地图任意位置可放置或移动图钉",
            .zhHant: "點擊地圖任意位置可放置或移動圖釘",
            .en: "Click anywhere on the map to place or move the pin",
            .ja: "地図の任意の場所をクリックしてピンを配置・移動できます"
        ],
        "mapPicker.resolving": [.zhHans: "正在解析地址...", .zhHant: "正在解析地址...", .en: "Resolving address...", .ja: "住所を取得中..."],
        "mapPicker.noSelection": [.zhHans: "尚未选择位置（请搜索或点击地图）", .zhHant: "尚未選擇位置（請搜尋或點擊地圖）", .en: "No location selected yet (search or click the map)", .ja: "場所が未選択です（検索または地図をクリック）"],
        "mapPicker.selectedPin": [.zhHans: "已选位置", .zhHant: "已選位置", .en: "Selected", .ja: "選択地点"],
        "mapPicker.radiusLabel": [.zhHans: "围栏半径", .zhHant: "圍欄半徑", .en: "Radius", .ja: "半径"],
        "mapPicker.confirm": [.zhHans: "确认选择", .zhHant: "確認選擇", .en: "Confirm Location", .ja: "この場所を選択"]
    ]
}
