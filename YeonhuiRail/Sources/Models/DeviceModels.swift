import Foundation

enum DeviceBrowserApp: String, CaseIterable, Identifiable {
    case webview = "WEBVIEW"
    case chrome = "CHROME"
    case samsung = "SAMSUNG"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .webview: return "WebView"
        case .chrome: return "Chrome"
        case .samsung: return "삼성 인터넷"
        }
    }
}

enum DeviceType: String, CaseIterable, Identifiable {
    case android = "ANDROID"
    case iphone = "IPHONE"
    case raw = "RAW"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .android: return "Android"
        case .iphone: return "iPhone"
        case .raw: return "직접 입력"
        }
    }
}

final class DeviceModel: Identifiable {
    let id: Int
    let name: String
    let value: String? // model code for Android, Safari version for iPhone, raw UA for RAW, nil for real device
    let type: DeviceType
    let os: String
    let webView: String
    let tablet: Bool

    var app: DeviceBrowserApp = .webview
    var chrome: String = "159.0.8154.81"
    var samsung: String = "31.0.0.81"
    var samsungEngine: String = "148"
    var importDetails: String = ""
    var measuredChrome: String = ""
    var measuredSamsung: String = ""
    var recordChrome: String = ""
    var recordSamsung: String = ""
    var recordEngine: String = ""

    init(
        id: Int,
        name: String,
        value: String?,
        type: DeviceType = .android,
        os: String = "14",
        webView: String = "",
        tablet: Bool = false
    ) {
        self.id = id
        self.name = name
        self.value = value
        self.type = type
        self.os = os
        self.webView = webView
        self.tablet = tablet
    }

    var isRealDevice: Bool {
        id == 0 && value == nil
    }

    var supportsBrowserChoice: Bool {
        type == .android && !isRealDevice
    }

    var browserName: String {
        if isRealDevice { return "iPhone 웹뷰" }
        switch type {
        case .raw: return "직접 입력"
        case .iphone: return "Safari"
        case .android: return app.label
        }
    }

    var engineVersion: String {
        switch app {
        case .samsung: return "\(samsungEngine).0.0.0"
        case .chrome: return chrome
        case .webview: return webView
        }
    }

    func iphoneAgent() -> String {
        let ver = value ?? "26.0"
        let major = Int(ver.split(separator: ".").first ?? "18") ?? 18
        let osToken = major >= 26 ? "18_6" : ver.replacingOccurrences(of: ".", with: "_")
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(osToken) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(ver) Mobile/15E148 Safari/604.1"
    }

    var platformVersion: String {
        let parts = (os + ".0.0").split(separator: ".")
        let p0 = parts.count > 0 ? parts[0] : "14"
        let p1 = parts.count > 1 ? parts[1] : "0"
        let p2 = parts.count > 2 ? parts[2] : "0"
        return "\(p0).\(p1).\(p2)"
    }

    var summary: String {
        if type == .iphone && id < DeviceModels.firstCustom {
            return "iPhone · Safari \(value ?? "")"
        }
        return name
    }

    var title: String {
        switch type {
        case .raw:
            return "\(name)\nUser-Agent 직접 입력"
        case .iphone:
            if id < DeviceModels.firstCustom {
                return "iPhone\nSafari \(value ?? "")"
            }
            return "\(name)\niPhone · Safari \(value ?? "")"
        case .android:
            guard let val = value else { return "\(name)\n현재 iPhone 기본값" }
            let base = "\(name)\n\(val)\nAndroid \(os)\(tablet ? " · 태블릿" : "")"
            let bver = app == .chrome ? chrome : (app == .samsung ? samsung : webView)
            return bver.isEmpty ? base : "\(base)\n\(app.label) \(bver)"
        }
    }
}

final class DeviceModels {
    static let firstCustom = 3
    static let iphone18 = -18
    static let iphone26 = -26

    private var all: [Int: DeviceModel] = [:]

    init() {
        all[0] = DeviceModel(id: 0, name: "실제 기기", value: nil)
        all[1] = DeviceModel(id: 1, name: "Redmi Note 13 Pro 5G", value: "2312DRA50G", type: .android, os: "16", webView: "159.0.8154.58", tablet: false)
        all[2] = DeviceModel(id: 2, name: "Galaxy Z Fold6", value: "SM-F956N", type: .android, os: "14", webView: "", tablet: false)
        all[Self.iphone26] = DeviceModel(id: Self.iphone26, name: "iPhone", value: "26.0", type: .iphone)
        all[Self.iphone18] = DeviceModel(id: Self.iphone18, name: "iPhone", value: "18.6", type: .iphone)
    }

    var items: [DeviceModel] {
        all.keys.sorted().compactMap { all[$0] }
    }

    func get(_ id: Int) -> DeviceModel {
        all[id] ?? all[0]!
    }

    func valid(_ id: Int) -> Bool {
        all[id] != nil
    }

    func remove(_ id: Int) {
        guard id >= Self.firstCustom else { return }
        all.removeValue(forKey: id)
    }

    static func validBrowserVersion(_ ver: String) -> Bool {
        ver.range(of: #"^[1-9][0-9]{0,3}(\.[0-9]{1,6}){3}$"#, options: .regularExpression) != nil
    }

    static func validateAndroid(code: String, os: String, webView: String) throws {
        if code.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9 ._+/-]{0,63}$"#, options: .regularExpression) == nil {
            throw ValidationError("모델 번호는 영문·숫자로 시작하고 공백과 . _ + / - 를 포함해 64자까지 입력할 수 있습니다.")
        }
        if os.range(of: #"^[1-9][0-9]?(\.[0-9]{1,2}){0,2}$"#, options: .regularExpression) == nil {
            throw ValidationError("Android 버전을 16 또는 15.0처럼 입력하세요.")
        }
        if !webView.isEmpty && !validBrowserVersion(webView) {
            throw ValidationError("WebView 버전을 159.0.8154.58처럼 입력하거나 비워 두세요.")
        }
    }

    func add(
        id: Int,
        name: String,
        value: String,
        type: DeviceType = .android,
        os: String = "14",
        webView: String = "",
        tablet: Bool = false,
        allowDuplicateSpec: Bool = false
    ) throws {
        if type == .android {
            try Self.validateAndroid(code: value, os: os, webView: webView)
        }
        if id < Self.firstCustom || valid(id) {
            throw ValidationError("기기 번호를 확인하세요.")
        }
        if name.isEmpty || name.count > 40 || name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            throw ValidationError("표시 이름은 1~40자로 입력하세요.")
        }
        if type == .iphone {
            if value.range(of: #"^[1-9][0-9]?\.(?:0|[1-9][0-9]?)$"#, options: .regularExpression) == nil {
                throw ValidationError("Safari 버전을 26.0처럼 숫자 두 부분으로 입력하세요.")
            }
        }
        if type == .raw {
            if value.isEmpty || value != value.trimmingCharacters(in: .whitespacesAndNewlines) {
                throw ValidationError("User-Agent 값을 앞뒤 공백 없이 입력하세요.")
            }
            for scalar in value.unicodeScalars {
                if scalar.value < 0x20 || scalar.value > 0x7E {
                    throw ValidationError("User-Agent는 영문, 숫자, 공백과 ASCII 기호로 한 줄만 입력하세요.")
                }
            }
        }
        for existing in items where existing.id >= 0 {
            if existing.name.caseInsensitiveCompare(name) == .orderedSame {
                throw ValidationError("이미 등록한 이름 또는 동일한 기기 구성입니다.")
            }
            if !allowDuplicateSpec && type == .android && existing.type == .android {
                if let ev = existing.value,
                   ev.caseInsensitiveCompare(value) == .orderedSame,
                   existing.os == os,
                   existing.webView == webView,
                   existing.tablet == tablet {
                    throw ValidationError("이미 등록한 이름 또는 동일한 기기 구성입니다.")
                }
            }
        }
        all[id] = DeviceModel(id: id, name: name, value: value, type: type, os: os, webView: webView, tablet: tablet)
    }

    func customUserAgent(for id: Int) -> String? {
        let model = get(id)
        if model.isRealDevice { return nil }
        return userAgent(for: id, defaultAgent: "")
    }

    func userAgent(for id: Int, defaultAgent: String) -> String {
        let model = get(id)
        if model.type == .raw { return model.value ?? defaultAgent }
        if model.type == .iphone { return model.iphoneAgent() }
        guard let code = model.value else { return defaultAgent }

        if model.app == .chrome && !model.measuredChrome.isEmpty && model.chrome == model.recordChrome {
            return model.measuredChrome
        }
        if model.app == .samsung && !model.measuredSamsung.isEmpty && model.samsung == model.recordSamsung && model.samsungEngine == model.recordEngine {
            return model.measuredSamsung
        }
        if model.app != .webview {
            let samParts = model.samsung.split(separator: ".")
            let samVer = samParts.count >= 2 ? "\(samParts[0]).\(samParts[1])" : "31.0"
            let engMajor = model.engineVersion.split(separator: ".").first ?? "148"
            let samToken = model.app == .samsung ? "SamsungBrowser/\(samVer) " : ""
            let mobToken = model.tablet ? "" : "Mobile "
            return "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) \(samToken)Chrome/\(engMajor).0.0.0 \(mobToken)Safari/537.36"
        }

        // Android WebView UA synthesis (on iOS defaultAgent is iOS Safari, so synthesize a realistic Android WebView UA)
        let wvVer = model.webView.isEmpty ? "135.0.7049.111" : model.webView
        let mobToken = model.tablet ? "" : "Mobile "
        return "Mozilla/5.0 (Linux; Android \(model.os); \(code); wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/\(wvVer) \(mobToken)Safari/537.36"
    }
}

struct DeviceFileData {
    var name: String = ""
    var model: String = ""
    var os: String = "14"
    var webView: String = ""
    var tablet: Bool = false
    var chrome: String = ""
    var samsung: String = ""
    var engine: String = ""
    var chromeUA: String = ""
    var samsungUA: String = ""
    var browserIndex: Int = 0
    var browserVersion: String = ""
    var summary: String = ""
    var rawJSON: String = ""

    static func parse(_ jsonString: String) throws -> DeviceFileData {
        guard let data = jsonString.data(using: .utf8),
              data.count <= 32768,
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ValidationError("32KB 이하의 연희선 기기 정보 JSON 파일인지 확인하세요.")
        }
        // Support both RailDevice file format and built-in test page copied JSON
        let model = (obj["model"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let os = (obj["os"] as? String ?? obj["ver"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let webView = (obj["webView"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveOS: String
        if os == "Android", let ver = obj["ver"] as? String {
            effectiveOS = ver
        } else {
            effectiveOS = os
        }
        try DeviceModels.validateAndroid(code: model, os: effectiveOS, webView: webView)

        var out = DeviceFileData()
        out.name = (obj["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        out.model = model
        out.os = effectiveOS
        out.webView = webView
        if let tab = obj["tablet"] as? Bool {
            out.tablet = tab
        } else if let kind = obj["kind"] as? String {
            out.tablet = (kind == "tablet")
        }
        out.chrome = obj["chrome"] as? String ?? ""
        out.samsung = obj["samsung"] as? String ?? ""
        out.engine = obj["samsungEngine"] as? String ?? obj["engine"] as? String ?? ""
        if let cr = obj["chromeReading"] as? [String: Any], let ua = cr["ua"] as? String {
            out.chromeUA = ua
        }
        if let sr = obj["samsungReading"] as? [String: Any], let ua = sr["ua"] as? String {
            out.samsungUA = ua
        }
        out.summary = "\(model) · Android \(effectiveOS)\(out.tablet ? " · 태블릿" : "")"
        out.rawJSON = jsonString
        return out
    }

    func apply(to model: DeviceModel) {
        if !chrome.isEmpty { model.chrome = chrome }
        if !samsung.isEmpty { model.samsung = samsung }
        if !engine.isEmpty { model.samsungEngine = engine }
        model.importDetails = summary
        model.measuredChrome = chromeUA
        model.measuredSamsung = samsungUA
        model.recordChrome = model.chrome
        model.recordSamsung = model.samsung
        model.recordEngine = model.samsungEngine
    }
}

struct ValidationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
