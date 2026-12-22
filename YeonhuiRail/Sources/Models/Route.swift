import Foundation

enum RouteCountry: String, CaseIterable, Identifiable {
    case all = "ALL"
    case south = "SOUTH"
    case north = "NORTH"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: return "전체"
        case .south: return "남한"
        case .north: return "북한"
        }
    }

    func matches(_ stop: RouteStop) -> Bool {
        switch self {
        case .all: return true
        case .south: return !stop.north
        case .north: return stop.north
        }
    }
}

enum RouteOrder: String, CaseIterable, Identifiable {
    case recent = "RECENT"
    case rarity = "RARITY"
    case name = "NAME"
    case size = "SIZE"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .recent: return "최근 발견순"
        case .rarity: return "희소도순"
        case .name: return "이름순"
        case .size: return "도시 규모순"
        }
    }
}

enum RouteRegion: String {
    case mainland = "MAINLAND"
    case jeju = "JEJU"
    case ulleung = "ULLEUNG"
}

enum RouteWeather: String {
    case clear = "CLEAR"
    case breeze = "BREEZE"
    case wind = "WIND"
    case shower = "SHOWER"
    case mist = "MIST"
    case snow = "SNOW"
    case ice = "ICE"
    case frost = "FROST"
}

struct RouteStop: Identifiable, Equatable, Hashable {
    let row: Int
    let cityRow: Int
    let label: String
    let north: Bool
    let people: Int
    let size: Int
    let parade: Bool
    let restricted: Bool
    let ruin: Bool
    let showpiece: Bool
    let weight: Int
    let weather: RouteWeather
    let region: RouteRegion
    let scenery: String

    var id: String { label }

    private static let southThresholds = [30000, 65000, 130000, 400000, 500000, 1_000_000]
    private static let northThresholds = [20000, 35000, 60000, 90000, 120000, 250000]
    private static let rarityLabels = ["", "매우 희귀", "희귀", "드묾", "보통", "흔함"]

    init(row: Int, cityRowCounter: Int, cols: [String]) {
        self.row = row
        let isNorth = cols[0] == "KP"
        self.north = isNorth
        self.label = cols[1] + "역"
        let pop = Int(cols[2]) ?? 0
        self.people = pop
        let sz = Self.sizeFor(north: isNorth, people: pop)
        self.size = sz
        self.cityRow = (!isNorth && sz >= 5) ? cityRowCounter : -1
        let kind = cols[4]
        self.parade = (kind == "parade")
        self.restricted = (kind == "restricted")
        self.ruin = self.restricted || (kind == "ruin")
        self.showpiece = self.parade || (kind == "showpiece")
        self.weight = Int(cols[5]) ?? 3
        self.weather = RouteWeather(rawValue: cols[6]) ?? .clear
        self.region = RouteRegion(rawValue: cols[7]) ?? .mainland
        self.scenery = cols[8]
    }

    static func sizeFor(north: Bool, people: Int) -> Int {
        var idx = 0
        for threshold in (north ? northThresholds : southThresholds) {
            if people >= threshold { idx += 1 }
        }
        return idx
    }

    var isCity: Bool { cityRow >= 0 }

    var details: String {
        "\(north ? "북한" : "남한") · 도시 규모 \(size + 1)/7"
    }

    var halfPlatform: Int {
        if size == 6 { return 191 }
        if size == 5 { return 153 }
        return size * 16 + 61
    }

    var isHighland: Bool {
        label == "진안역" || label == "풍서역"
    }

    var highlight: String {
        if parade { return "★ 선전 1등" }
        if restricted { return "★ 문제 1등" }
        if isHighland { return "◆ 고산 전망" }
        if weight == 1 { return "★ 해상교 1등" }
        return ""
    }

    var rarity: String {
        guard weight >= 0 && weight < Self.rarityLabels.count else { return "" }
        return Self.rarityLabels[weight]
    }
}

final class StationDeck {
    let stops: [RouteStop]
    private var recent: [RouteStop?]
    private var recentIndex = 0

    init() {
        var loaded: [RouteStop] = []
        if let url = Bundle.main.url(forResource: "stations", withExtension: "tsv", subdirectory: "WebAssets")
            ?? Bundle.main.url(forResource: "stations", withExtension: "tsv"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            var cityCounter = 0
            for line in text.components(separatedBy: .newlines) where !line.isEmpty {
                let cols = line.components(separatedBy: "\t")
                guard cols.count >= 9 else { continue }
                let stop = RouteStop(row: loaded.count, cityRowCounter: cityCounter, cols: cols)
                if stop.isCity { cityCounter += 1 }
                loaded.append(stop)
            }
        }
        self.stops = loaded
        self.recent = Array(repeating: nil, count: min(5, max(0, loaded.count - 1)))
    }

    var count: Int { stops.count }

    func stop(named label: String) -> RouteStop? {
        stops.first { $0.label == label }
    }

    private func isEligible(_ stop: RouteStop) -> Bool {
        !recent.contains { $0 == stop }
    }

    func next() -> RouteStop {
        let totalWeight = stops.reduce(0) { $0 + (isEligible($1) ? $1.weight : 0) }
        guard totalWeight > 0 else { return stops[0] }
        var pick = Int.random(in: 0..<totalWeight)
        for s in stops where isEligible(s) {
            pick -= s.weight
            if pick < 0 {
                if !recent.isEmpty {
                    recent[recentIndex] = s
                    recentIndex = (recentIndex + 1) % recent.count
                }
                return s
            }
        }
        return stops[0]
    }
}

final class RailRoute {
    static let extraX = 144
    static let extraY = 25
    static let seaStart = 1940
    static let summitEnd = -1380
    static let summitStart = 3140
    private static let waterEnd = 235

    let deck: StationDeck?
    let fast: Bool
    let logo: Bool
    let replayMs: Int

    var from: RouteRegion = .mainland
    var stop: RouteStop?
    var origin: Int = 0
    var startMs: Int64 = 0
    var x: Int = 0
    var position: Float = 0
    var cameraLead: Float = 0
    var focus: Float = 160
    var panoramaOrigin: Int = 0
    var extraTravel: Double = 0
    private var sadAt: Int = 1000
    private var shortCity: Bool = false

    init(deck: StationDeck, fast: Bool, logo: Bool) {
        self.deck = deck
        self.fast = fast
        self.logo = logo
        self.replayMs = 0
    }

    init(replayStop: RouteStop) {
        self.deck = nil
        self.fast = false
        self.logo = false
        let initialOrigin: Int
        if replayStop.region != .mainland {
            initialOrigin = Self.approachRoom(replayStop) + Self.seaStart
        } else if replayStop.isHighland {
            initialOrigin = Self.summitStart
        } else if replayStop.isCity {
            initialOrigin = 1090
        } else {
            initialOrigin = 930
        }
        let endX = replayStop.isHighland ? Self.summitEnd : (replayStop.isCity ? -750 : -610)
        self.replayMs = Int(ceil(Double(initialOrigin - endX) / 0.073))
        enter(stop: replayStop, origin: initialOrigin, nowMs: 0)
    }

    static func approachRoom(_ stop: RouteStop) -> Int {
        if stop.region == .ulleung { return 1390 }
        if stop.isHighland { return 2970 }
        return stop.isCity ? 620 : 460
    }

    static func ease(_ value: Float) -> Float {
        let clamped = max(0, min(1, value))
        return clamped * clamped * (3 - 2 * clamped)
    }

    private func lookAhead(_ pos: Float) -> Float {
        let limit = Float(min(origin, 930))
        if pos <= 160 || pos >= limit { return 0 }
        let mid = min(445.0, (limit - 160.0) * 0.56 + 160.0)
        return (mid - 160.0) * 0.56
            * Self.ease((limit - pos) / (limit - mid))
            * Self.ease((pos - 160.0) / (mid - 160.0))
    }

    func advance(nowMs: Int64) {
        focus = 160
        if stop == nil, let deck = deck {
            let nextStop = deck.next()
            var startX: Int
            if nextStop.region != from {
                startX = fast ? 1590 : Self.seaStart
            } else if nextStop.isHighland {
                startX = fast ? 2580 : Self.summitStart
            } else if nextStop.isCity {
                startX = fast ? 568 : 1090
            } else {
                startX = fast ? 410 : 930
            }
            if logo {
                startX = nextStop.region != from ? 2150 : (nextStop.isHighland ? 3640 : 1670)
            }
            if nextStop.region != from {
                startX += Self.approachRoom(nextStop)
            }
            enter(stop: nextStop, origin: startX, nowMs: nowMs)
        }
        guard let currentStop = stop else { return }
        var elapsed = max(0, nowMs - startMs)
        if replayMs > 0 {
            elapsed = min(elapsed, Int64(replayMs))
        }
        if shortCity {
            extraTravel = min(390.0, Double(elapsed) * 390.0 / 2700.0)
        }
        let speed = fast ? 0.154 : 0.073
        let rawPos = Float(Double(origin) - Double(elapsed) * speed - (shortCity ? extraTravel : 0))
        cameraLead = lookAhead(rawPos)
        position = rawPos - cameraLead
        x = Int(position.rounded())

        if replayMs == 0, let deck = deck {
            let threshold = currentStop.isHighland ? Self.summitEnd : (currentStop.isCity ? -750 : -610)
            if x < threshold {
                let nextStop = deck.next()
                let nextOrigin: Int
                if nextStop.region != currentStop.region {
                    nextOrigin = (logo ? 3000 : 2450) + Self.approachRoom(nextStop)
                } else if nextStop.isHighland {
                    nextOrigin = logo ? 3900 : 3670
                } else if !nextStop.isCity {
                    nextOrigin = fast ? 1970 : 1500
                } else {
                    nextOrigin = fast ? 2150 : 1640
                }
                enter(stop: nextStop, origin: nextOrigin, nowMs: nowMs)
            }
        }
    }

    func enter(stop nextStop: RouteStop, origin newOrigin: Int, nowMs: Int64) {
        let isFirst = (stop == nil)
        if let prev = stop {
            from = prev.region
            panoramaOrigin = (panoramaOrigin + 320) % 1280
        }
        stop = nextStop
        startMs = nowMs
        cameraLead = 0
        origin = newOrigin
        x = newOrigin
        position = Float(newOrigin)
        if crossesSea {
            sadAt = Int.random(in: 800...1290)
        }
        shortCity = isFirst && nextStop.isCity && fast && !logo
    }

    var crossesSea: Bool {
        guard let s = stop else { return false }
        return from != s.region
    }

    var islandArrival: Bool {
        guard let s = stop else { return false }
        return crossesSea && s.region == .ulleung
    }

    var viaUlleung: Bool {
        guard let s = stop else { return false }
        return from == .ulleung || s.region == .ulleung
    }

    func bridgePosition() -> Float {
        guard let s = stop else { return 0 }
        return position - Float(Self.approachRoom(s))
    }

    func bridgeX() -> Int {
        guard let s = stop else { return 0 }
        return x - Self.approachRoom(s)
    }

    func bridgeStart() -> Int { bridgeX() - 1600 }
    func bridgeEnd() -> Int { bridgeX() - Self.waterEnd }

    func altitude() -> Float {
        guard let s = stop, s.isHighland else { return 0 }
        return Self.ease((3090 - position) / 1240) * Self.ease((position + 1360) / 1350)
    }

    func mountainPass() -> Float {
        guard let s = stop, s.isHighland else { return 0 }
        return Self.ease((3090 - position) / 510) * Self.ease((position + 1360) / 815)
    }

    func overlook() -> Float {
        guard let s = stop, s.isHighland else { return 0 }
        let e = Self.ease((2580 - position) / 730) * Self.ease((position - 490) / 610)
        return e / ((1 - e) * 0.9 + 1)
    }

    func ridgeZoom() -> Float { overlook() }

    func pullback() -> Float {
        guard crossesSea, let s = stop else { return 0 }
        let bp = position - Float(Self.approachRoom(s))
        let e1 = Self.ease((1565 - bp) / 255)
        let e2 = islandArrival ? Self.ease((90 + bp) / 525) : Self.ease((bp - 575) / 180)
        return e1 * e2
    }

    func wide() -> Float { max(pullback(), ridgeZoom()) }

    func islandBlend() -> Float {
        guard islandArrival else { return 0 }
        return Self.ease((bridgePosition() + 730) / 640)
    }

    func bend() -> Float {
        let diff = position - focus
        let mag = Float(tan(Double(Self.ease((abs(diff) - 100) / 600)) * 0.48) * 160.0 / tan(0.48))
        return diff < 0 ? -mag : mag
    }

    func foreshortening() -> Float {
        let diff = abs(position - focus)
        return Float(cos(sin(Double.pi * Double(Self.ease((diff - 100) / 600))) * 0.43))
    }

    func coverage() -> Float {
        guard let s = stop else { return 0 }
        let dist = abs(position - focus)
        var e = s.isCity ? Self.ease((900 - dist) / 470) : Self.ease((740 - dist) / 455)
        if crossesSea {
            e *= Self.ease((555 - position + Float(Self.approachRoom(s))) / 290)
        }
        if islandArrival {
            e *= (1 - islandBlend())
        }
        return (1 - overlook()) * e
    }

    func canDiscover() -> Bool {
        let raw = position + cameraLead
        return replayMs == 0 && stop != nil && raw >= 40 && raw <= 280
    }

    func logoOpacity() -> Float {
        guard logo, let s = stop else { return 0 }
        var e = Self.ease((abs(position - focus) - (s.isCity ? 520 : 280)) / 100)
        if crossesSea && position > 160 {
            e *= Self.ease((position - Float(Self.approachRoom(s)) - 1920) / 125)
        }
        return (1 - mountainPass()) * e
    }

    func mood() -> Int {
        guard let s = stop else { return 0 }
        if s.restricted && coverage() > 0.05 { return 3 }
        if crossesSea && bridgeX() < 1615 && bridgeX() > (islandArrival ? -305 : 520) {
            return 1
        }
        return overlook() > 0.03 ? 2 : 0
    }

    func wistful() -> Bool {
        crossesSea && abs(bridgeX() - sadAt) < 65
    }

    func stationApproachMs() -> Int {
        Int((Double(origin - 654) / 0.073).rounded())
    }

    func townScale() -> Float {
        (stop?.isCity ?? false) ? 0.66 : 0.60
    }

    func townCentre() -> Float {
        let factor: Float = (stop?.isCity ?? false) ? 0.35 : 0.33
        return focus + (position - focus) * factor + bend() * 1.35
    }

    func horizonCentre() -> Float {
        focus + (position - focus) * 0.23 + bend() * 1.25
    }

    func gloomCentre() -> Float {
        let sign: Float = position < 160 ? -1 : 1
        return focus + (position - focus) * 0.45 + bend() + sign * ridgeZoom() * 144
    }

    func frameStation(_ pan: Float) {
        guard let s = stop else { return }
        let e = Self.ease(pan / 218)
        if e == 0 { return }
        let targetFocus = 160 - min(360, 0.5 * pan)
        let rawPos = position + cameraLead
        let lim = Float(min(origin, s.isHighland ? 490 : (crossesSea ? 640 : 908)))
        let excess = max(0, rawPos - targetFocus)
        let span = max(1, (lim - targetFocus) * 0.55)
        let desiredLead = min(0.88 * excess * (excess / (19 + excess)) * Self.ease((lim - rawPos) / span), 0.49 * pan + 142)
        cameraLead += (desiredLead - cameraLead) * e
        position = rawPos - cameraLead
        x = Int(position.rounded())
        let endX: Float = s.isCity ? -750 : -610
        focus = (targetFocus - 160) * e * Self.ease((lim - rawPos) / span) * Self.ease((rawPos - endX) / (targetFocus - endX - 75)) + 160
    }

    func departureX(elapsedSec d: Double, base: Double, trainWidth: Int, extendedWidth: Int, panorama: Double = 0) -> Double {
        let phase = d.truncatingRemainder(dividingBy: 4.0)
        let margin = Double(wide()) * 144.0 + 8.0
        if phase < 0.8 {
            let t = 1.0 - phase / 0.8
            let fromX = d < 4.0 ? (base - 160.0) : (-margin - Double(trainWidth) - panorama)
            return base + (fromX - base) * t * t
        }
        let t = min(1.0, (phase - 0.8) / 1.8)
        let toX = 320.0 + margin + Double(extendedWidth) - Double(trainWidth)
        return base + (toX - base) * t * t * (1.5 - 0.5 * t)
    }
}
