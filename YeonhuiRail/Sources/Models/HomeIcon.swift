import UIKit

enum HomeIconGroup: String, CaseIterable, Identifiable {
    case day = "DAY"
    case night = "NIGHT"
    case crew = "CREW"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .day: return "5덕"
        case .night: return "25덕"
        case .crew: return "카와이한 승무원"
        }
    }
}

enum HomeIcon: String, CaseIterable, Identifiable {
    case ktx, jujak, mugunghwa, bidulgi
    case steam, kiha, ix
    case crew0, crew1, crew2, crew3, crew4, crew5, crew6

    var id: String { rawValue }

    var group: HomeIconGroup {
        switch self {
        case .ktx, .jujak, .mugunghwa, .bidulgi: return .day
        case .steam, .kiha, .ix: return .night
        case .crew0, .crew1, .crew2, .crew3, .crew4, .crew5, .crew6: return .crew
        }
    }

    var isPortrait: Bool { group == .crew }

    var previewSpriteName: String { "appicon_\(rawValue)" }

    // nil resets to primary AppIcon (ktx)
    var iosAlternateIconName: String? {
        self == .ktx ? nil : "AppIcon-\(rawValue)"
    }

    var displayName: String {
        switch self {
        case .ktx: return "KTX 청룡"
        case .jujak: return "KTX 주작"
        case .mugunghwa: return "무궁화호"
        case .bidulgi: return "비둘기호"
        case .steam: return "8620"
        case .kiha: return "키하07S"
        case .ix: return "IX호"
        case .crew0: return "하치로쿠"
        case .crew1: return "후카미"
        case .crew2: return "나기"
        case .crew3: return "레이나"
        case .crew4: return "폴레트"
        case .crew5: return "올리비"
        case .crew6: return "히비키"
        }
    }

    static func automatic(vintage: Bool) -> HomeIcon {
        vintage ? .steam : .ktx
    }

    static func choice(id: String?, portrait: Bool) -> HomeIcon? {
        guard let id, let found = HomeIcon(rawValue: id), found.isPortrait == portrait else { return nil }
        return found
    }

    static func applyToSystem(_ icon: HomeIcon, completion: ((Bool) -> Void)? = nil) {
        DispatchQueue.main.async {
            guard UIApplication.shared.supportsAlternateIcons else {
                completion?(false)
                return
            }
            let target = icon.iosAlternateIconName
            if UIApplication.shared.alternateIconName == target {
                completion?(true)
                return
            }
            UIApplication.shared.setAlternateIconName(target) { err in
                completion?(err == nil)
            }
        }
    }
}
