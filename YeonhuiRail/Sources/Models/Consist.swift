import Foundation

enum ConsistCar: String, CaseIterable, Identifiable, Codable {
    case mugunghwa = "MUGUNGHWA"
    case bidulgi = "BIDULGI"
    case steam = "STEAM"
    case kiha = "KIHA"
    case ix = "IX"
    case coachMugunghwa = "COACH_MUGUNGHWA"
    case coachBidulgi = "COACH_BIDULGI"
    case coachSteam = "COACH_STEAM"
    case coachIx = "COACH_IX"
    case coal = "COAL"
    case iron = "IRON"
    case limestone = "LIMESTONE"
    case empty = "EMPTY"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mugunghwa: return "7400호대"
        case .bidulgi: return "4100호대"
        case .steam: return "8620형"
        case .kiha: return "키하07S"
        case .ix: return "IX호"
        case .coachMugunghwa: return "무궁화호 객차"
        case .coachBidulgi: return "비둘기호 객차"
        case .coachSteam: return "8620 객차"
        case .coachIx: return "IX호 객차"
        case .coal: return "석탄"
        case .iron: return "철광석"
        case .limestone: return "석회석"
        case .empty: return "빈 화차"
        }
    }

    var isPowered: Bool {
        switch self {
        case .mugunghwa, .bidulgi, .steam, .kiha, .ix: return true
        default: return false
        }
    }

    var categoryIndex: Int {
        if isPowered { return 0 }
        if rawValue.hasPrefix("COACH_") { return 1 }
        return 2
    }

    static let groupNames = ["동력차", "객차", "화차"]
}

struct Consist: Equatable {
    static let maxCars = 64
    let cars: [ConsistCar]

    init?(_ cars: [ConsistCar]) {
        guard !cars.isEmpty, cars.count <= Self.maxCars, cars[0].isPowered else { return nil }
        self.cars = cars
    }

    var size: Int { cars.count }
    func at(_ index: Int) -> ConsistCar { cars[index] }

    func encode() -> String {
        cars.map(\.rawValue).joined(separator: ",")
    }

    func firstOfType(_ index: Int) -> Bool {
        let target = cars[index]
        for i in 0..<index where cars[i] == target { return false }
        return true
    }

    static func decode(leadTrain: String, raw: String?) -> Consist? {
        guard let raw, !raw.isEmpty, raw.count <= 1536 else { return nil }
        var parsed: [ConsistCar] = []
        for token in raw.components(separatedBy: ",") {
            guard let car = ConsistCar(rawValue: token) else { return nil }
            parsed.append(car)
        }
        guard let consist = Consist(parsed), consist.at(0).rawValue == leadTrain else { return nil }
        return consist
    }

    static func legacy(leadTrain: String, trailingName: String) -> Consist? {
        if trailingName == "DEFAULT" { return nil }
        guard let lead = ConsistCar(rawValue: leadTrain) else { return nil }
        var list = [lead]
        if trailingName != "SOLO" {
            let car = ConsistCar(rawValue: trailingName)
                ?? ConsistCar(rawValue: "COACH_" + trailingName)
            if var c = car {
                if c.isPowered, let coach = ConsistCar(rawValue: "COACH_" + c.rawValue) {
                    c = coach
                }
                let repeatCount = (c == .coachMugunghwa || c == .coachBidulgi) ? 4 : (c == .coachIx ? 2 : 1)
                for _ in 0..<repeatCount { list.append(c) }
            }
        }
        return Consist(list)
    }
}
