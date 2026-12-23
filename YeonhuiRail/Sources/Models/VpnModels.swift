import Foundation
import Security
import Darwin

struct IpPrefix: Equatable {
    let network: [UInt8]
    let length: Int

    static func parseAddress(_ raw: String) throws -> [UInt8] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 45, !trimmed.contains("%") else {
            throw ValidationError("숫자 IP 주소가 아닙니다")
        }
        if trimmed.contains(":") {
            var addr6 = in6_addr()
            guard inet_pton(AF_INET6, trimmed, &addr6) == 1 else {
                throw ValidationError("잘못된 IPv6 주소입니다")
            }
            // Reject IPv4-mapped addresses just like IpPrefix.java
            let bytes = withUnsafeBytes(of: &addr6) { Array($0) }
            let isV4Mapped = bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xFF && bytes[11] == 0xFF
            if isV4Mapped {
                throw ValidationError("IPv4 매핑 주소는 지원하지 않습니다")
            }
            return bytes
        } else {
            let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 4 else { throw ValidationError("숫자 IP 주소가 아닙니다") }
            var out: [UInt8] = []
            for p in parts {
                let s = String(p)
                guard s.range(of: #"^(0|[1-9][0-9]{0,2})$"#, options: .regularExpression) != nil,
                      let v = Int(s), v >= 0 && v <= 255 else {
                    throw ValidationError("잘못된 IPv4 주소입니다")
                }
                out.append(UInt8(v))
            }
            return out
        }
    }

    static func parse(_ cidr: String) throws -> IpPrefix {
        let parts = cidr.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let bits = Int(parts[1]), bits >= 0 else {
            throw ValidationError("CIDR 형식이 아닙니다")
        }
        var addr = try parseAddress(String(parts[0]))
        guard bits <= addr.count * 8 else {
            throw ValidationError("잘못된 접두사 길이입니다")
        }
        for bit in bits..<(addr.count * 8) {
            addr[bit / 8] &= ~UInt8(128 >> (bit % 8))
        }
        return IpPrefix(network: addr, length: bits)
    }
}

enum VpnRules {
    static func validate(_ conf: String) throws {
        let trimmed = conf.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ValidationError("WireGuard 설정을 입력하세요.")
        }
        guard conf.utf8.count <= 131_072 else {
            throw ValidationError("WireGuard 설정은 128 KB 이하여야 합니다.")
        }

        var section = ""
        var hasPrivateKey = false
        var addresses: [String] = []
        var dnsServers: [String] = []
        var peerCount = 0
        var curPeerHasPub = false
        var curPeerHasEndpoint = false
        var curPeerAllowed: [IpPrefix] = []
        var allAllowed: [IpPrefix] = []

        func finishPeer() throws {
            guard peerCount > 0 else { return }
            if !curPeerHasPub { throw ValidationError("피어마다 PublicKey가 필요합니다.") }
            if curPeerAllowed.isEmpty { throw ValidationError("피어마다 AllowedIPs가 필요합니다.") }
            if !curPeerHasEndpoint { throw ValidationError("피어마다 Endpoint가 필요합니다.") }
        }

        for rawLine in conf.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if let hashIdx = line.firstIndex(of: "#") {
                line = String(line[..<hashIdx]).trimmingCharacters(in: .whitespaces)
            }
            if line.isEmpty { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                let sec = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces).lowercased()
                if section == "peer" { try finishPeer() }
                if sec == "interface" {
                    section = "interface"
                } else if sec == "peer" {
                    section = "peer"
                    peerCount += 1
                    curPeerHasPub = false
                    curPeerHasEndpoint = false
                    curPeerAllowed = []
                } else {
                    throw ValidationError("WireGuard 설정 형식을 확인하세요.")
                }
                continue
            }
            guard let eq = line.firstIndex(of: "=") else {
                throw ValidationError("WireGuard 설정 형식을 확인하세요.")
            }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces).lowercased()
            let val = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)

            if section == "interface" {
                switch key {
                case "privatekey":
                    guard let d = Data(base64Encoded: val), d.count == 32 else {
                        throw ValidationError("WireGuard 설정 형식을 확인하세요.")
                    }
                    hasPrivateKey = true
                case "address":
                    for part in val.split(separator: ",") {
                        let p = part.trimmingCharacters(in: .whitespaces)
                        guard !p.isEmpty else { continue }
                        if p.contains("/") { _ = try IpPrefix.parse(p) } else { _ = try IpPrefix.parseAddress(p) }
                        addresses.append(p)
                    }
                case "dns":
                    for part in val.split(separator: ",") {
                        let p = part.trimmingCharacters(in: .whitespaces)
                        guard !p.isEmpty else { continue }
                        if (try? IpPrefix.parseAddress(p)) == nil {
                            throw ValidationError("DNS 검색 도메인은 지원하지 않습니다.")
                        }
                        dnsServers.append(p)
                    }
                case "includedapplications", "excludedapplications":
                    throw ValidationError("앱별 분할 설정은 지원하지 않습니다.")
                default:
                    break
                }
            } else if section == "peer" {
                switch key {
                case "publickey":
                    guard let d = Data(base64Encoded: val), d.count == 32 else {
                        throw ValidationError("WireGuard 설정 형식을 확인하세요.")
                    }
                    curPeerHasPub = true
                case "presharedkey":
                    guard let d = Data(base64Encoded: val), d.count == 32 else {
                        throw ValidationError("WireGuard 설정 형식을 확인하세요.")
                    }
                case "endpoint":
                    guard !val.isEmpty, val.contains(":") else {
                        throw ValidationError("피어마다 Endpoint가 필요합니다.")
                    }
                    curPeerHasEndpoint = true
                case "allowedips":
                    for part in val.split(separator: ",") {
                        let p = part.trimmingCharacters(in: .whitespaces)
                        guard !p.isEmpty else { continue }
                        let pfx = try IpPrefix.parse(p)
                        curPeerAllowed.append(pfx)
                        allAllowed.append(pfx)
                    }
                default:
                    break
                }
            } else {
                throw ValidationError("WireGuard 설정 형식을 확인하세요.")
            }
        }
        if section == "peer" { try finishPeer() }

        guard hasPrivateKey, !addresses.isEmpty, peerCount > 0 else {
            throw ValidationError("주소와 피어가 필요합니다.")
        }

        let allV4 = allAllowed.allSatisfy { $0.network.count == 4 }
        let hasV4Default = allAllowed.contains { $0.network.count == 4 && $0.length == 0 }
        let ipv4FullTunnel = allV4 && hasV4Default
        if ipv4FullTunnel && !dnsServers.isEmpty {
            let hasV4Dns = dnsServers.contains { (try? IpPrefix.parseAddress($0).count) == 4 }
            if !hasV4Dns {
                throw ValidationError("IPv4 전체 터널에는 IPv4 DNS 서버를 지정하세요.")
            }
        }
    }
}

struct VpnEntry: Codable, Identifiable, Equatable {
    var id: String { name }
    var name: String
    var profile: String
    var expectedIp: String
}

struct VpnCatalog: Codable, Equatable {
    static let limit = 32
    static let maxName = 48
    static let originalName = "기본"

    var selected: String = ""
    var entries: [VpnEntry] = []

    var names: [String] { entries.map(\.name) }
    var isEmpty: Bool { entries.isEmpty }

    func entry(named name: String?) -> VpnEntry? {
        let target = (name == nil || name!.isEmpty) ? selected : name!
        return entries.first { $0.name == target }
    }

    func has(_ name: String?) -> Bool {
        if let name, !name.isEmpty {
            return entries.contains { $0.name == name }
        }
        return !selected.isEmpty && entries.contains { $0.name == selected }
    }

    static func validName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= maxName,
              name == name.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        var hasNonSpace = false
        for s in name.unicodeScalars {
            if CharacterSet.controlCharacters.contains(s) || s.value == 0x2028 || s.value == 0x2029 {
                return false
            }
            if !CharacterSet.whitespaces.contains(s) { hasNonSpace = true }
        }
        return hasNonSpace
    }

    mutating func save(originalName: String?, newName: String, profile: String, expectedIp: String, makeDefault: Bool) throws {
        guard Self.validName(newName) else {
            throw ValidationError("프로필 이름을 1~48자로 입력하세요.")
        }
        let isNew = (originalName == nil || originalName!.isEmpty)
        let oldIdx = isNew ? nil : entries.firstIndex { $0.name == originalName! }
        let dupIdx = entries.firstIndex { $0.name == newName }
        if !isNew && oldIdx == nil {
            throw ValidationError("수정할 프로필을 다시 선택하세요.")
        }
        if let dupIdx, dupIdx != oldIdx {
            throw ValidationError("이미 사용 중인 프로필 이름입니다.")
        }
        if isNew && entries.count >= Self.limit {
            throw ValidationError("프로필은 32개까지 저장할 수 있습니다.")
        }
        try VpnRules.validate(profile)
        let cleanIp = expectedIp.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanIp.isEmpty {
            do {
                _ = try IpPrefix.parseAddress(cleanIp)
            } catch {
                throw ValidationError("희망 IP에 IPv4 또는 IPv6 주소 하나만 입력하세요.")
            }
        }
        let item = VpnEntry(name: newName, profile: profile, expectedIp: cleanIp)
        if let oldIdx {
            entries[oldIdx] = item
        } else {
            entries.append(item)
        }
        if makeDefault || selected.isEmpty || selected == originalName {
            selected = newName
        }
    }

    mutating func delete(named name: String) throws -> String {
        guard let idx = entries.firstIndex(where: { $0.name == name }) else {
            throw ValidationError("삭제할 프로필을 선택하세요.")
        }
        entries.remove(at: idx)
        if selected == name {
            selected = entries.first?.name ?? ""
        }
        return selected
    }

    mutating func select(named name: String) throws {
        guard entries.contains(where: { $0.name == name }) else {
            throw ValidationError("선택한 VPN 프로필을 찾을 수 없습니다.")
        }
        selected = name
    }

    func exportMap() -> [String: Any] {
        guard !entries.isEmpty else { return [:] }
        var map: [String: Any] = [
            "count": Int32(entries.count),
            "selected": selected
        ]
        for (i, e) in entries.enumerated() {
            map["name.\(i)"] = e.name
            map["profile.\(i)"] = e.profile
            map["expectedIp.\(i)"] = e.expectedIp
        }
        return map
    }

    static func fromBackupMap(_ map: [String: Any]) throws -> VpnCatalog {
        var cat = VpnCatalog()
        if let profile = map["profile"] as? String {
            let ip = map["expectedIp"] as? String ?? ""
            try VpnRules.validate(profile)
            if !ip.isEmpty { _ = try IpPrefix.parseAddress(ip) }
            cat.entries = [VpnEntry(name: originalName, profile: profile, expectedIp: ip)]
            cat.selected = originalName
            return cat
        }
        guard let countVal = map["count"] else { return cat }
        let count: Int
        if let n = countVal as? Int32 { count = Int(n) }
        else if let n = countVal as? Int { count = n }
        else { throw ValidationError("VPN 백업 형식을 확인하세요.") }
        guard count >= 1 && count <= limit,
              let sel = map["selected"] as? String else {
            throw ValidationError("VPN 백업 형식을 확인하세요.")
        }
        for i in 0..<count {
            guard let name = map["name.\(i)"] as? String,
                  let prof = map["profile.\(i)"] as? String,
                  let ip = map["expectedIp.\(i)"] as? String,
                  validName(name) else {
                throw ValidationError("VPN 프로필의 이름, 구성 또는 희망 IP를 확인하세요.")
            }
            try VpnRules.validate(prof)
            if !ip.isEmpty { _ = try IpPrefix.parseAddress(ip) }
            cat.entries.append(VpnEntry(name: name, profile: prof, expectedIp: ip))
        }
        guard cat.entries.contains(where: { $0.name == sel }) else {
            throw ValidationError("VPN 프로필의 이름, 구성 또는 희망 IP를 확인하세요.")
        }
        cat.selected = sel
        return cat
    }
}

enum VpnKeychain {
    private static let service = "kr.co.fusionland.yeonhuirail.vpn"
    private static let account = "vpn-catalog-v1"

    private static var fallbackURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = base.appendingPathComponent("YeonhuiRail", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        var mutableDir = dir
        try? mutableDir.setResourceValues(rv)
        return dir.appendingPathComponent("vpn-catalog.dat")
    }

    static func load() -> VpnCatalog {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data,
           let decoded = try? JSONDecoder().decode(VpnCatalog.self, from: data) {
            return decoded
        }
        if let url = fallbackURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(VpnCatalog.self, from: data) {
            return decoded
        }
        return VpnCatalog()
    }

    static func save(_ catalog: VpnCatalog) throws {
        let data = try JSONEncoder().encode(catalog)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        if catalog.isEmpty {
            if let url = fallbackURL { try? FileManager.default.removeItem(at: url) }
            return
        }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecSuccess {
            if let url = fallbackURL { try? FileManager.default.removeItem(at: url) }
            return
        }
        // Fallback for sideload certificates without Keychain access-group entitlements (-34018)
        guard let url = fallbackURL else {
            throw ValidationError("VPN 구성을 저장하지 못했습니다. (코드 \(status))")
        }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var rv = URLResourceValues()
            rv.isExcludedFromBackup = true
            var mutableURL = url
            try? mutableURL.setResourceValues(rv)
        } catch {
            throw ValidationError("VPN 구성을 저장하지 못했습니다.")
        }
    }
}
