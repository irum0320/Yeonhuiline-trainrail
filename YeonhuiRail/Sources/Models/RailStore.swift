import Foundation
import Combine

enum ReplayTrain: String, CaseIterable, Identifiable {
    case ktx = "KTX"
    case jujak = "JUJAK"
    case mugunghwa = "MUGUNGHWA"
    case bidulgi = "BIDULGI"
    case steam = "STEAM"
    case kiha = "KIHA"
    case ix = "IX"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ktx: return "KTX 청룡"
        case .jujak: return "KTX 주작"
        case .mugunghwa: return "무궁화호"
        case .bidulgi: return "비둘기호"
        case .steam: return "8620"
        case .kiha: return "키하07S"
        case .ix: return "IX호"
        }
    }

    var omakeDisplayName: String {
        canChangeConsist ? (ConsistCar(rawValue: rawValue)?.label ?? label) : label
    }

    var imageName: String {
        switch self {
        case .ktx: return "ktx"
        case .jujak: return "ktx_jujak"
        case .mugunghwa: return "mugunghwa"
        case .bidulgi: return "bidulgi_train"
        case .steam: return "hachiroku_train"
        case .kiha: return "kiha"
        case .ix: return "ix_train"
        }
    }

    var runImageName: String? {
        switch self {
        case .ktx: return "ktx_run"
        case .jujak: return "ktx_jujak_run"
        case .mugunghwa: return "mugunghwa_run"
        case .bidulgi: return "bidulgi_train_run"
        default: return nil
        }
    }

    var iconName: String {
        switch self {
        case .ktx: return "bullet"
        case .jujak: return "bullet_jujak"
        case .mugunghwa: return "diesel_7400"
        case .bidulgi: return "diesel_4100"
        case .steam: return "steam"
        case .kiha: return "railcar"
        case .ix: return "steam_ix"
        }
    }

    var crew: CrewMotion? {
        switch self {
        case .steam: return .express
        case .kiha: return .local
        case .ix: return .ix
        default: return nil
        }
    }

    var isNight: Bool { crew != nil }

    var engineOffset: Int {
        switch self {
        case .steam: return 211
        case .ix: return 166
        default: return 0
        }
    }

    var lampX: Int {
        switch self {
        case .ktx, .jujak: return 320
        case .mugunghwa: return 294
        case .bidulgi: return 298
        case .steam: return 332
        case .kiha: return 199
        case .ix: return 287
        }
    }

    var lampY: Int {
        switch self {
        case .ktx, .jujak: return 35
        case .mugunghwa: return 10
        case .bidulgi: return 18
        case .steam: return 13
        case .kiha: return 33
        case .ix: return 13
        }
    }

    var headLeft: Int {
        switch self {
        case .mugunghwa: return 159
        case .bidulgi: return 183
        case .steam: return 148
        case .ix: return 164
        default: return 0
        }
    }

    var canChangeConsist: Bool {
        self != .ktx && self != .jujak
    }

    func inspectorRow() -> Int {
        guard let crew else { return 0 }
        return crew.first + Int.random(in: 0..<crew.count)
    }

    static func fleet(vintage: Bool) -> [ReplayTrain] {
        allCases.filter { $0.isNight == vintage }
    }

    static func standard(vintage: Bool, mode: Int) -> ReplayTrain {
        switch mode {
        case 0: return vintage ? .steam : .ktx
        case 1: return vintage ? .kiha : .mugunghwa
        default: return vintage ? .ix : .bidulgi
        }
    }
}

final class RailStore: ObservableObject {
    static let randomKtxKey = "KTX_RANDOM"
    static let modeTitles = ["직행렬차", "완행렬차", "정비"]
    static let stepTitles = ["VPN", "위치", "에이전트", "검증", "사이트"]
    static let themeTitles = ["5덕", "25덕"]
    static let kihaLoads = ["kiha_run", "kiha_iron", "kiha_limestone", "kiha_empty"]

    private let railDefaults: UserDefaults
    private let webDefaults: UserDefaults

    @Published var revision: Int = 0
    @Published var vpnCatalog: VpnCatalog

    let deck = StationDeck()
    let quizBank = RailQuizBank()
    let devices = DeviceModels()

    private(set) var nextDeviceId: Int = DeviceModels.firstCustom
    @Published var replayPaint: ReplayTrain = Bool.random() ? .ktx : .jujak
    var dayExpress: ReplayTrain = Int.random(in: 0..<10) == 0 ? .jujak : .ktx
    var randomDraws: [ReplayTrain] = (0..<3).map { _ in Bool.random() ? .ktx : .jujak }
    var kihaImage: String = "kiha"

    init() {
        self.railDefaults = UserDefaults(suiteName: "kr.co.fusionland.railway") ?? .standard
        self.webDefaults = UserDefaults(suiteName: "kr.co.fusionland.web") ?? .standard
        self.vpnCatalog = VpnKeychain.load()
        loadCustomDevices()
        newPlatform()
    }

    private func bump() {
        revision += 1
    }

    func newPlatform() {
        randomDraws = (0..<3).map { _ in Bool.random() ? .ktx : .jujak }
        dayExpress = Int.random(in: 0..<10) == 0 ? .jujak : .ktx
        kihaImage = drawKiha()
    }

    func drawKiha() -> String {
        Int.random(in: 0..<10) != 0 ? "kiha" : Self.kihaLoads.randomElement()!
    }

    private func loadCustomDevices() {
        nextDeviceId = max(DeviceModels.firstCustom, railDefaults.integer(forKey: "nextDevice"))
        let dict = railDefaults.dictionaryRepresentation()
        for (key, value) in dict where key.hasPrefix("model.") {
            guard let id = Int(key.dropFirst(6)), id >= DeviceModels.firstCustom,
                  let raw = value as? String else { continue }
            let parts = raw.components(separatedBy: "\n")
            let hasDetails = dict["details.\(id)"] != nil
            let hasBrowser = dict["browser.\(id)"] != nil
            if parts.count == 6 {
                try? devices.add(
                    id: id,
                    name: parts[0],
                    value: parts[1],
                    type: .android,
                    os: parts[3],
                    webView: parts[4],
                    tablet: parts[5] == "tablet",
                    allowDuplicateSpec: hasDetails || hasBrowser
                )
            } else if parts.count == 3 {
                let type: DeviceType = parts[2] == "iPhone" ? .iphone : .raw
                try? devices.add(id: id, name: parts[0], value: parts[1], type: type)
            } else if parts.count == 2 {
                try? devices.add(id: id, name: parts[0], value: parts[1], type: .android)
            }
            if id >= nextDeviceId { nextDeviceId = id + 1 }
        }
        for model in devices.items where model.type == .android {
            if let det = railDefaults.string(forKey: "details.\(model.id)"),
               let parsed = try? DeviceFileData.parse(det) {
                parsed.apply(to: model)
            }
            if let b = railDefaults.string(forKey: "browser.\(model.id)") {
                let parts = b.components(separatedBy: "\n")
                if parts.count == 4, let app = DeviceBrowserApp(rawValue: parts[0]) {
                    model.app = app
                    model.chrome = parts[1]
                    model.samsung = parts[2]
                    model.samsungEngine = parts[3]
                }
            }
        }
    }

    // MARK: - Theme & Intro
    var needsThemeChoice: Bool {
        !introduced && !saved && railDefaults.object(forKey: "vintage") == nil
    }

    var introduced: Bool {
        railDefaults.bool(forKey: "intro")
    }

    func finishIntro() {
        railDefaults.set(true, forKey: "intro")
        bump()
    }

    var themeLocked: Bool {
        railDefaults.bool(forKey: "theme.quizRequired")
    }

    var vintage: Bool {
        themeLocked || railDefaults.bool(forKey: "vintage")
    }

    func firstTheme(vintage: Bool) {
        guard needsThemeChoice else { return }
        railDefaults.set(vintage, forKey: "vintage")
        railDefaults.set(vintage, forKey: "theme.quizRequired")
        syncHomeIcon()
        bump()
    }

    func setVintage(_ value: Bool) {
        guard !themeLocked else { return }
        railDefaults.set(value, forKey: "vintage")
        syncHomeIcon()
        bump()
    }

    func certify(round: QuizRound) {
        guard themeLocked && round.passed else { return }
        railDefaults.set(false, forKey: "theme.quizRequired")
        railDefaults.set(false, forKey: "vintage")
        syncHomeIcon()
        bump()
    }

    // MARK: - Defaults & Trip
    var saved: Bool {
        railDefaults.bool(forKey: "saved")
    }

    var autoExpress: Bool {
        saved && railDefaults.bool(forKey: "express")
    }

    var autoVpn: Bool {
        webDefaults.bool(forKey: "auto")
    }

    func setAutoVpn(_ value: Bool) {
        webDefaults.set(value, forKey: "auto")
        bump()
    }

    var lastUrl: String {
        Trip.https(webDefaults.string(forKey: "lastUrl"))
    }

    func setLastUrl(_ url: String) {
        let norm = Trip.https(url)
        if !norm.isEmpty {
            webDefaults.set(norm, forKey: "lastUrl")
        }
    }

    func readTrip() -> Trip {
        let src = saved ? railDefaults : webDefaults
        var t = Trip()
        t.vpn = src.object(forKey: "vpn") != nil ? src.bool(forKey: "vpn") : autoVpn
        t.real = src.bool(forKey: "realLocation")
        t.jitter = src.bool(forKey: "jitter")
        if let latObj = src.object(forKey: "lat") as? NSNumber {
            t.lat = Double(bitPattern: UInt64(bitPattern: latObj.int64Value))
        }
        if let lonObj = src.object(forKey: "lon") as? NSNumber {
            t.lon = Double(bitPattern: UInt64(bitPattern: lonObj.int64Value))
        }
        if !Trip.validCoordinates(lat: t.lat, lon: t.lon) {
            t.lat = 37.5665
            t.lon = 126.978
        }
        let ag = src.integer(forKey: "agent")
        t.agent = devices.valid(ag) ? ag : 0
        t.site = railDefaults.string(forKey: "site") ?? ""
        t.profile = vpnCatalog.selected
        return t
    }

    func saveDefaults(trip: Trip, autoExpress: Bool) {
        writeSelection(to: railDefaults, trip: trip)
        railDefaults.set(true, forKey: "saved")
        railDefaults.set(trip.vpn, forKey: "vpn")
        railDefaults.set(trip.site, forKey: "site")
        railDefaults.set(autoExpress, forKey: "express")
        if !trip.profile.isEmpty && vpnCatalog.has(trip.profile) {
            var cat = vpnCatalog
            try? cat.select(named: trip.profile)
            try? saveVpnCatalog(cat)
        }
        bump()
    }

    func applyToBrowser(trip: Trip) {
        writeSelection(to: webDefaults, trip: trip)
        bump()
    }

    private func writeSelection(to defaults: UserDefaults, trip: Trip) {
        defaults.set(trip.real, forKey: "realLocation")
        defaults.set(trip.jitter, forKey: "jitter")
        defaults.set(Int64(bitPattern: trip.lat.bitPattern), forKey: "lat")
        defaults.set(Int64(bitPattern: trip.lon.bitPattern), forKey: "lon")
        defaults.set(trip.agent, forKey: "agent")
    }

    // MARK: - Devices & PWA
    func pwa(for id: Int) -> Bool {
        railDefaults.bool(forKey: "pwa.\(id)")
    }

    func setPwa(for id: Int, enabled: Bool) {
        railDefaults.set(enabled, forKey: "pwa.\(id)")
        bump()
    }

    func saveBrowser(_ model: DeviceModel) {
        let encoded = "\(model.app.rawValue)\n\(model.chrome)\n\(model.samsung)\n\(model.samsungEngine)"
        railDefaults.set(encoded, forKey: "browser.\(model.id)")
        bump()
    }

    func addDevice(
        name: String,
        value: String,
        type: DeviceType,
        os: String = "14",
        webView: String = "",
        tablet: Bool = false,
        deviceFile: DeviceFileData? = nil,
        app: DeviceBrowserApp = .webview,
        browserVer: String = "",
        samsungEngine: String = ""
    ) throws -> Int {
        let id = nextDeviceId
        try devices.add(
            id: id,
            name: name,
            value: value,
            type: type,
            os: os,
            webView: webView,
            tablet: tablet,
            allowDuplicateSpec: deviceFile != nil || app != .webview
        )
        let model = devices.get(id)
        if let df = deviceFile {
            df.apply(to: model)
            if !df.rawJSON.isEmpty {
                railDefaults.set(df.rawJSON, forKey: "details.\(id)")
            }
        }
        if type == .android {
            model.app = app
            if app == .chrome && !browserVer.isEmpty { model.chrome = browserVer }
            if app == .samsung {
                if !browserVer.isEmpty { model.samsung = browserVer }
                if !samsungEngine.isEmpty { model.samsungEngine = samsungEngine }
            }
            saveBrowser(model)
        }
        let suffix: String
        switch type {
        case .iphone: suffix = "\niPhone"
        case .raw: suffix = "\nUser-Agent"
        case .android: suffix = "\nAndroid\n\(os)\n\(webView)\n\(tablet ? "tablet" : "phone")"
        }
        railDefaults.set("\(name)\n\(value)\(suffix)", forKey: "model.\(id)")
        nextDeviceId = id + 1
        railDefaults.set(nextDeviceId, forKey: "nextDevice")
        bump()
        return id
    }

    func removeDevice(id: Int) -> Bool {
        guard id >= DeviceModels.firstCustom,
              railDefaults.integer(forKey: "agent") != id,
              webDefaults.integer(forKey: "agent") != id else { return false }
        devices.remove(id)
        railDefaults.removeObject(forKey: "model.\(id)")
        railDefaults.removeObject(forKey: "pwa.\(id)")
        railDefaults.removeObject(forKey: "browser.\(id)")
        railDefaults.removeObject(forKey: "details.\(id)")
        bump()
        return true
    }

    // MARK: - Saved Locations & Sites
    func savedLocations() -> [SavedLocation] {
        guard let str = webDefaults.string(forKey: "savedLocations"),
              let data = str.data(using: .utf8),
              let arr = try? JSONDecoder().decode([SavedLocation].self, from: data) else {
            return []
        }
        return arr
    }

    func saveLocations(_ list: [SavedLocation]) {
        if let data = try? JSONEncoder().encode(list),
           let str = String(data: data, encoding: .utf8) {
            webDefaults.set(str, forKey: "savedLocations")
            bump()
        }
    }

    func savedSitesCatalog() -> SavedSitesCatalog {
        SavedSitesCatalog.decode(railDefaults.string(forKey: "savedSites") ?? "")
    }

    func saveSitesCatalog(_ catalog: SavedSitesCatalog) {
        railDefaults.set(catalog.encode(), forKey: "savedSites")
        bump()
    }

    // MARK: - VPN Catalog
    func saveVpnCatalog(_ catalog: VpnCatalog) throws {
        try VpnKeychain.save(catalog)
        self.vpnCatalog = catalog
        bump()
    }

    // MARK: - Station Discovery & Omake
    func firstSeen(_ stop: RouteStop) -> Int64 {
        let v = railDefaults.object(forKey: "seen.\(stop.label)") as? NSNumber
        return v?.int64Value ?? 0
    }

    func discover(_ stop: RouteStop) {
        if firstSeen(stop) == 0 {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            railDefaults.set(nowMs, forKey: "seen.\(stop.label)")
            bump()
        }
    }

    var discoveredCount: Int {
        deck.stops.filter { firstSeen($0) > 0 }.count
    }

    var allStationsDiscovered: Bool {
        deck.count > 0 && discoveredCount == deck.count
    }

    var allReplaysUnlocked: Bool {
        railDefaults.bool(forKey: "omake.unlocked")
    }

    func unlockAllReplays() {
        railDefaults.set(true, forKey: "omake.unlocked")
        railDefaults.set(RouteCountry.all.rawValue, forKey: "omake.country")
        bump()
    }

    var omakeCountry: RouteCountry {
        RouteCountry(rawValue: railDefaults.string(forKey: "omake.country") ?? "") ?? .all
    }

    func setOmakeCountry(_ country: RouteCountry) {
        railDefaults.set(country.rawValue, forKey: "omake.country")
        bump()
    }

    var omakeOrder: RouteOrder {
        RouteOrder(rawValue: railDefaults.string(forKey: "omake.order") ?? "") ?? .recent
    }

    func setOmakeOrder(_ order: RouteOrder) {
        railDefaults.set(order.rawValue, forKey: "omake.order")
        bump()
    }

    // MARK: - Trains & Dispatch & Consists
    private func dispatchKey(mode: Int) -> String {
        "dispatch.\(vintage ? "25." : "5.")\(mode)"
    }

    func randomAssignment(mode: Int) -> Bool {
        !vintage && allStationsDiscovered && railDefaults.string(forKey: dispatchKey(mode: mode)) == Self.randomKtxKey
    }

    func fixedTrain(mode: Int) -> ReplayTrain? {
        guard allStationsDiscovered,
              let raw = railDefaults.string(forKey: dispatchKey(mode: mode)),
              let t = ReplayTrain(rawValue: raw),
              t.isNight == vintage else { return nil }
        return t
    }

    func assignedTrain(mode: Int) -> ReplayTrain {
        if randomAssignment(mode: mode) { return randomDraws[min(mode, randomDraws.count - 1)] }
        if let fixed = fixedTrain(mode: mode) { return fixed }
        if mode == 0 && !vintage { return dayExpress }
        return ReplayTrain.standard(vintage: vintage, mode: mode)
    }

    func assignTrain(mode: Int, train: ReplayTrain) {
        guard allStationsDiscovered, train.isNight == vintage else { return }
        railDefaults.set(train.rawValue, forKey: dispatchKey(mode: mode))
        bump()
    }

    func assignRandomKtx(mode: Int) {
        guard !vintage, allStationsDiscovered else { return }
        railDefaults.set(Self.randomKtxKey, forKey: dispatchKey(mode: mode))
        bump()
    }

    func resetTrains() {
        for i in 0..<Self.modeTitles.count {
            railDefaults.removeObject(forKey: dispatchKey(mode: i))
        }
        bump()
    }

    var isReplayRandom: Bool {
        railDefaults.string(forKey: "omake.train") == Self.randomKtxKey
    }

    var replayTrain: ReplayTrain {
        if isReplayRandom { return replayPaint }
        let def: ReplayTrain = vintage ? .kiha : .mugunghwa
        if let raw = railDefaults.string(forKey: "omake.train"),
           let t = ReplayTrain(rawValue: raw) {
            return t
        }
        return def
    }

    func setReplayTrain(_ train: ReplayTrain) {
        railDefaults.set(train.rawValue, forKey: "omake.train")
        bump()
    }

    func setReplayRandom() {
        railDefaults.set(Self.randomKtxKey, forKey: "omake.train")
        rollReplay()
        bump()
    }

    func rollReplay() {
        if isReplayRandom {
            replayPaint = Bool.random() ? .ktx : .jujak
        }
    }

    func consist(for train: ReplayTrain) -> Consist? {
        guard train.canChangeConsist else { return nil }
        let key = "omake.consist.\(train.rawValue)"
        if let raw = railDefaults.string(forKey: key) {
            return Consist.decode(leadTrain: train.rawValue, raw: raw)
        }
        if let legacy = railDefaults.string(forKey: "omake.trailing.\(train.rawValue)") {
            return Consist.legacy(leadTrain: train.rawValue, trailingName: legacy)
        }
        return nil
    }

    func saveConsist(for train: ReplayTrain, consist: Consist?) {
        guard train.canChangeConsist else { return }
        let leadName = consist?.at(0).rawValue ?? train.rawValue
        railDefaults.set(leadName, forKey: "omake.train")
        railDefaults.removeObject(forKey: "omake.trailing.\(leadName)")
        if let consist {
            railDefaults.set(consist.encode(), forKey: "omake.consist.\(leadName)")
        } else {
            railDefaults.removeObject(forKey: "omake.consist.\(leadName)")
        }
        bump()
    }

    // MARK: - Home Icon
    var savedHomeIcon: HomeIcon? {
        let faces = railDefaults.bool(forKey: "launcher.faces")
        let key = faces ? "launcher.portrait" : "launcher.train"
        return HomeIcon.choice(id: railDefaults.string(forKey: key), portrait: faces)
    }

    var automaticHomeIcon: Bool {
        !allStationsDiscovered || savedHomeIcon == nil || railDefaults.bool(forKey: "launcher.auto")
    }

    var currentHomeIcon: HomeIcon {
        automaticHomeIcon ? HomeIcon.automatic(vintage: vintage) : (savedHomeIcon ?? HomeIcon.automatic(vintage: vintage))
    }

    func setHomeIcon(followTheme: Bool, manualChoice: HomeIcon, completion: ((Bool) -> Void)? = nil) {
        guard allStationsDiscovered else {
            completion?(false)
            return
        }
        railDefaults.set(followTheme, forKey: "launcher.auto")
        railDefaults.set(manualChoice.isPortrait, forKey: "launcher.faces")
        railDefaults.set(manualChoice.rawValue, forKey: manualChoice.isPortrait ? "launcher.portrait" : "launcher.train")
        syncHomeIcon(completion: completion)
        bump()
    }

    func syncHomeIcon(completion: ((Bool) -> Void)? = nil) {
        HomeIcon.applyToSystem(currentHomeIcon, completion: completion)
    }

    // MARK: - Encrypted Backup (.yhr) Snapshot & Restore
    func createBackupSnapshot() -> BackupPayload {
        let railAllowed = Set([
            "saved", "vpn", "realLocation", "jitter", "lat", "lon", "agent", "site", "express",
            "intro", "vintage", "theme.quizRequired", "nextDevice", "savedSites",
            "omake.unlocked", "omake.country", "omake.order", "omake.train",
            "launcher.auto", "launcher.faces", "launcher.train", "launcher.portrait"
        ])
        let railPrefixes = ["seen.", "model.", "pwa.", "browser.", "details.", "dispatch.", "omake.consist.", "omake.trailing."]

        var railMap: [String: Any] = [:]
        for (k, v) in railDefaults.dictionaryRepresentation() {
            if railAllowed.contains(k) || railPrefixes.contains(where: { k.hasPrefix($0) }) {
                if let normalized = normalizeForBackup(key: k, value: v) {
                    railMap[k] = normalized
                }
            }
        }
        let webAllowed = Set(["auto", "realLocation", "jitter", "lat", "lon", "agent", "savedLocations", "lastUrl"])
        var webMap: [String: Any] = [:]
        for (k, v) in webDefaults.dictionaryRepresentation() where webAllowed.contains(k) {
            if k == "lastUrl", let s = v as? String, Trip.https(s) != s { continue }
            if let normalized = normalizeForBackup(key: k, value: v) {
                webMap[k] = normalized
            }
        }
        return BackupPayload(
            version: 2,
            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            rail: railMap,
            web: webMap,
            vpn: vpnCatalog.exportMap()
        )
    }

    private func normalizeForBackup(key: String, value: Any) -> Any? {
        if let s = value as? String { return s }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() { return num.boolValue }
            if key == "lat" || key == "lon" || key.hasPrefix("seen.") {
                return num.int64Value
            }
            return num.int32Value
        }
        return nil
    }

    func restoreBackup(_ payload: BackupPayload) throws {
        // Validate VPN first if present
        var restoredVpn: VpnCatalog?
        if !payload.vpn.isEmpty {
            restoredVpn = try VpnCatalog.fromBackupMap(payload.vpn)
        }
        // Clear & rewrite railDefaults
        for k in railDefaults.dictionaryRepresentation().keys {
            railDefaults.removeObject(forKey: k)
        }
        for (k, v) in payload.rail {
            railDefaults.set(v, forKey: k)
        }
        // Clear & rewrite webDefaults
        for k in webDefaults.dictionaryRepresentation().keys {
            webDefaults.removeObject(forKey: k)
        }
        for (k, v) in payload.web {
            webDefaults.set(v, forKey: k)
        }
        if let restoredVpn {
            try saveVpnCatalog(restoredVpn)
        }
        // Reload custom devices
        for m in devices.items where m.id >= DeviceModels.firstCustom {
            devices.remove(m.id)
        }
        loadCustomDevices()
        syncHomeIcon()
        bump()
    }
}
