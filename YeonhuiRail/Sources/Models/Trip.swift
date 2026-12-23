import Foundation

struct Trip: Equatable {
    static let testURL = "https://appassets.androidplatform.net/assets/test.html"
    static let verifyURL = "https://appassets.androidplatform.net/assets/verify.html"

    var vpn: Bool = false
    var profile: String = ""
    var real: Bool = false
    var jitter: Bool = false
    var lat: Double = 37.5665
    var lon: Double = 126.978
    var agent: Int = 0
    var site: String = ""

    static func https(_ input: String?) -> String {
        guard let raw = input?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              !raw.hasPrefix("//"),
              !raw.contains("\\") else { return "" }
        let candidate = raw.contains("://") ? raw : "https://\(raw)"
        guard let comps = URLComponents(string: candidate),
              let scheme = comps.scheme?.lowercased(), scheme == "https",
              let host = comps.host, !host.isEmpty, host != ".",
              comps.user == nil, comps.password == nil,
              host.lowercased() != "appassets.androidplatform.net" else { return "" }
        if let port = comps.port, (port <= 0 || port > 65535) { return "" }
        return comps.url?.absoluteString ?? ""
    }

    static func validCoordinates(lat: Double, lon: Double) -> Bool {
        lat.isFinite && lon.isFinite && abs(lat) <= 90 && abs(lon) <= 180
    }

    static func parseCoordinates(latText: String, lonText: String) throws -> (Double, Double) {
        guard let lat = Double(latText.trimmingCharacters(in: .whitespacesAndNewlines)),
              let lon = Double(lonText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw ValidationError("위도와 경도를 숫자로 입력하세요.")
        }
        guard validCoordinates(lat: lat, lon: lon) else {
            throw ValidationError("위도는 -90~90, 경도는 -180~180 범위입니다.")
        }
        return (lat, lon)
    }

    var destination: String {
        if site.isEmpty { return "미설정" }
        if site == Self.testURL { return "내장 테스트" }
        return URL(string: site)?.host ?? "주소 확인 필요"
    }

    var locationName: String {
        if real { return "실제 위치" }
        return String(format: "%.5f, %.5f", lat, lon)
    }

    var validLocation: Bool {
        real || Self.validCoordinates(lat: lat, lon: lon)
    }

    func missing(saved: Bool, validProfile: Bool, devices: DeviceModels) -> String {
        if !saved { return "정비에서 기본값을 저장하세요." }
        if vpn && !validProfile { return "WireGuard 설정을 저장하세요." }
        if !validLocation { return "위치 기본값을 확인하세요." }
        if !devices.valid(agent) { return "에이전트를 선택하세요." }
        if site.isEmpty || site == Self.testURL || site != Self.https(site) {
            return "정비에서 접속할 사이트를 지정하세요."
        }
        return ""
    }
}

enum Boarding {
    static let introMs: Int64 = 2700
    static let maxHandshakeAgeMs: Int64 = 180_000
    static let timeoutMs: Int64 = 35_000

    enum Result {
        case wait, open, block
    }

    static func check(
        requireIntroDelay: Bool,
        needsVpn: Bool,
        vpnConfirmed: Bool,
        vpnStopped: Bool,
        vpnFailed: Bool,
        elapsedMs: Int64
    ) -> Result {
        if vpnFailed { return .block }
        let networkReady = needsVpn ? vpnConfirmed : vpnStopped
        if networkReady {
            return (!requireIntroDelay || elapsedMs >= introMs) ? .open : .wait
        }
        return elapsedMs >= timeoutMs ? .block : .wait
    }

    static func recent(startedAtMs: Int64, lastHandshakeMs: Int64, nowMs: Int64) -> Bool {
        startedAtMs > 0 && lastHandshakeMs >= (startedAtMs - 2000) && lastHandshakeMs <= (nowMs + 5000) && (nowMs - lastHandshakeMs) <= maxHandshakeAgeMs
    }
}

struct SavedLocation: Codable, Identifiable, Equatable {
    var id: String { "\(name)|\(lat)|\(lon)" }
    let name: String
    let lat: Double
    let lon: Double
}

struct SavedSite: Identifiable, Equatable {
    var id: String { url }
    let name: String
    let url: String

    var hostDisplay: String {
        guard let comps = URLComponents(string: url), let host = comps.host else { return url }
        if let port = comps.port, port != 443 { return "\(host):\(port)" }
        return host
    }

    var addressKey: String {
        guard let comps = URLComponents(string: url), let host = comps.host else { return url }
        let portStr = (comps.port == nil || comps.port == 443) ? "" : ":\(comps.port!)"
        let path = comps.percentEncodedPath.isEmpty ? "/" : comps.percentEncodedPath
        let query = comps.percentEncodedQuery.map { "?\($0)" } ?? ""
        let frag = comps.percentEncodedFragment.map { "#\($0)" } ?? ""
        return "https://\(host)\(portStr)\(path)\(query)\(frag)"
    }
}

struct SavedSitesCatalog {
    static let limit = 100
    static let nameLimit = 40
    static let urlLimit = 8192

    var sites: [SavedSite] = []

    static func decode(_ raw: String) -> SavedSitesCatalog {
        var cat = SavedSitesCatalog()
        guard !raw.isEmpty else { return cat }
        for line in raw.components(separatedBy: "\n") where !line.isEmpty {
            let parts = line.components(separatedBy: "\t")
            guard parts.count == 2 else { continue }
            try? cat.put(index: -1, name: parts[0], url: parts[1])
        }
        return cat
    }

    func encode() -> String {
        sites.map { "\($0.name)\t\($0.url)" }.joined(separator: "\n")
    }

    func find(url: String) -> Int? {
        let norm = Trip.https(url)
        guard !norm.isEmpty else { return nil }
        let key = SavedSite(name: "_", url: norm).addressKey
        return sites.firstIndex { $0.addressKey == key }
    }

    mutating func put(index: Int, name: String, url: String) throws {
        if index < 0 && sites.count >= Self.limit {
            throw ValidationError("사이트는 100곳까지 저장할 수 있습니다.")
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.count > Self.nameLimit {
            throw ValidationError("사이트 이름을 1~40자로 입력하세요.")
        }
        if trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            throw ValidationError("사이트 이름에는 줄바꿈이나 제어 문자를 넣을 수 없습니다.")
        }
        let norm = Trip.https(url)
        if norm.isEmpty {
            throw ValidationError("올바른 HTTPS 주소를 입력하세요.")
        }
        if norm.count > Self.urlLimit {
            throw ValidationError("주소가 너무 길어 저장할 수 없습니다.")
        }
        let candidate = SavedSite(name: trimmed, url: norm)
        for (i, existing) in sites.enumerated() where i != index {
            if existing.name.caseInsensitiveCompare(trimmed) == .orderedSame {
                throw ValidationError("이미 쓰는 사이트 이름입니다.")
            }
            if existing.addressKey == candidate.addressKey {
                throw ValidationError("이미 저장한 주소입니다.")
            }
        }
        if index < 0 {
            sites.append(candidate)
        } else if index < sites.count {
            sites[index] = candidate
        }
    }
}
