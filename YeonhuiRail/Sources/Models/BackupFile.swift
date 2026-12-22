import Foundation
import Security
import CryptoKit
import CommonCrypto

// 100% wire-compatible with Android BackupFile.java (YRAILBK v1 & v2, PBKDF2-HMAC-SHA256 600,000 iters, AES-256-GCM)
struct BackupPayload {
    let version: Int
    let createdAtMs: Int64
    let rail: [String: Any]
    let web: [String: Any]
    let vpn: [String: Any]

    var summaryText: String {
        let seenCount = rail.keys.filter { $0.hasPrefix("seen.") }.count
        let modelCount = rail.keys.filter { $0.hasPrefix("model.") }.count
        var locCount = 0
        if let locStr = web["savedLocations"] as? String,
           let d = locStr.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
            locCount = arr.count
        }
        let siteCount = SavedSitesCatalog.decode(rail["savedSites"] as? String ?? "").sites.count
        let vpnCount: Int
        if let c = vpn["count"] as? Int32 { vpnCount = Int(c) }
        else if let c = vpn["count"] as? Int { vpnCount = c }
        else if vpn["profile"] != nil { vpnCount = 1 }
        else { vpnCount = 0 }
        let vpnDesc = vpnCount > 0 ? "현재 VPN 구성 \(vpnCount)개" : "VPN 구성 미포함"
        return "발견한 역 \(seenCount)곳 · 추가 기기 \(modelCount)개 · 저장한 좌표 \(locCount)개\n저장한 사이트 \(siteCount)개 · \(vpnDesc)"
    }
}

enum BackupCodec {
    private static let magic: [UInt8] = [89, 82, 65, 73, 76, 66, 75] // "YRAILBK"
    private static let versionByte: UInt8 = 2
    private static let saltLen = 16
    private static let nonceLen = 12
    private static let tagLen = 16
    private static let iterations: UInt32 = 600_000
    private static let headerLen = 7 + 1 + 16 + 12

    private static func deriveKey(password: String, salt: Data) throws -> SymmetricKey {
        guard password.count >= 8 && password.count <= 256,
              let passData = password.data(using: .utf8) else {
            throw ValidationError("암호를 8~256자로 입력하세요.")
        }
        var derived = Data(count: 32)
        let status = derived.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                passData.withUnsafeBytes { passBytes in
                    CCKeyDerivationPBKDF2(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passBytes.bindMemory(to: Int8.self).baseAddress,
                        passData.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterations,
                        derivedBytes.bindMemory(to: UInt8.self).baseAddress,
                        32
                    )
                }
            }
        }
        guard status == kCCSuccess else {
            throw ValidationError("키 파생에 실패했습니다.")
        }
        return SymmetricKey(data: derived)
    }

    static func encode(_ payload: BackupPayload, password: String) throws -> Data {
        var plain = Data()
        appendInt64(&plain, payload.createdAtMs)
        try appendMap(&plain, payload.rail)
        try appendMap(&plain, payload.web)
        if payload.version >= 2 {
            try appendMap(&plain, payload.vpn)
        }

        var salt = Data(count: saltLen)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, saltLen, $0.baseAddress!) }
        var nonceData = Data(count: nonceLen)
        _ = nonceData.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, nonceLen, $0.baseAddress!) }

        var header = Data(magic)
        header.append(UInt8(payload.version))
        header.append(salt)
        header.append(nonceData)

        let key = try deriveKey(password: password, salt: salt)
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let sealed = try AES.GCM.seal(plain, using: key, nonce: nonce, authenticating: header)

        var out = header
        out.append(sealed.ciphertext)
        out.append(sealed.tag)
        return out
    }

    static func decode(_ data: Data, password: String) throws -> BackupPayload {
        guard data.count >= headerLen + tagLen + 16,
              data.count <= 8_388_608 else {
            throw ValidationError("지원하지 않는 백업 파일입니다.")
        }
        guard Array(data.prefix(7)) == magic else {
            throw ValidationError("유효한 .yhr 백업 파일이 아닙니다.")
        }
        let ver = Int(data[7])
        guard ver == 1 || ver == 2 else {
            throw ValidationError("지원하지 않는 백업 버전입니다.")
        }
        let header = data.subdata(in: 0..<headerLen)
        let salt = data.subdata(in: 8..<(8 + saltLen))
        let nonceData = data.subdata(in: (8 + saltLen)..<headerLen)
        let bodyLen = data.count - headerLen - tagLen
        let ciphertext = data.subdata(in: headerLen..<(headerLen + bodyLen))
        let tag = data.subdata(in: (headerLen + bodyLen)..<data.count)

        let key = try deriveKey(password: password, salt: salt)
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
        let plain = try AES.GCM.open(box, using: key, authenticating: header)

        var cursor = 0
        let createdAt = try readInt64(plain, &cursor)
        let rail = try readMap(plain, &cursor)
        let web = try readMap(plain, &cursor)
        let vpn = ver >= 2 ? try readMap(plain, &cursor) : [:]
        guard cursor == plain.count else {
            throw ValidationError("백업 데이터가 손상되었습니다.")
        }
        return BackupPayload(version: ver, createdAtMs: createdAt, rail: rail, web: web, vpn: vpn)
    }

    // MARK: - Big-Endian DataOutputStream / DataInputStream format
    private static func appendInt32(_ d: inout Data, _ v: Int32) {
        var be = v.bigEndian
        withUnsafeBytes(of: &be) { d.append(contentsOf: $0) }
    }

    private static func appendInt64(_ d: inout Data, _ v: Int64) {
        var be = v.bigEndian
        withUnsafeBytes(of: &be) { d.append(contentsOf: $0) }
    }

    private static func appendText(_ d: inout Data, _ s: String) throws {
        let utf8 = Data(s.utf8)
        appendInt32(&d, Int32(utf8.count))
        d.append(utf8)
    }

    private static func appendMap(_ d: inout Data, _ map: [String: Any]) throws {
        appendInt32(&d, Int32(map.count))
        for (k, v) in map {
            try appendText(&d, k)
            if let b = v as? Bool {
                d.append(1)
                d.append(b ? 1 : 0)
            } else if let n = v as? Int32 {
                d.append(2)
                appendInt32(&d, n)
            } else if let n = v as? Int64 {
                d.append(3)
                appendInt64(&d, n)
            } else if let n = v as? Int {
                d.append(2)
                appendInt32(&d, Int32(n))
            } else if let s = v as? String {
                d.append(4)
                try appendText(&d, s)
            } else {
                throw ValidationError("지원하지 않는 설정 형식입니다.")
            }
        }
    }

    private static func readUInt8(_ d: Data, _ c: inout Int) throws -> UInt8 {
        guard c < d.count else { throw ValidationError("백업 데이터 끝 오류") }
        let v = d[c]; c += 1; return v
    }

    private static func readInt32(_ d: Data, _ c: inout Int) throws -> Int32 {
        guard c + 4 <= d.count else { throw ValidationError("백업 데이터 끝 오류") }
        var be: Int32 = 0
        _ = withUnsafeMutableBytes(of: &be) { d.copyBytes(to: $0, from: c..<(c + 4)) }
        c += 4
        return Int32(bigEndian: be)
    }

    private static func readInt64(_ d: Data, _ c: inout Int) throws -> Int64 {
        guard c + 8 <= d.count else { throw ValidationError("백업 데이터 끝 오류") }
        var be: Int64 = 0
        _ = withUnsafeMutableBytes(of: &be) { d.copyBytes(to: $0, from: c..<(c + 8)) }
        c += 8
        return Int64(bigEndian: be)
    }

    private static func readText(_ d: Data, _ c: inout Int, limit: Int) throws -> String {
        let len = Int(try readInt32(d, &c))
        guard len >= 0 && len <= limit && c + len <= d.count else {
            throw ValidationError("백업 문자열 길이 오류")
        }
        let sub = d.subdata(in: c..<(c + len))
        c += len
        guard let str = String(data: sub, encoding: .utf8) else {
            throw ValidationError("UTF-8 디코딩 실패")
        }
        return str
    }

    private static func readMap(_ d: Data, _ c: inout Int) throws -> [String: Any] {
        let count = Int(try readInt32(d, &c))
        guard count >= 0 && count <= 4096 else {
            throw ValidationError("잘못된 항목 수")
        }
        var out: [String: Any] = [:]
        for _ in 0..<count {
            let key = try readText(d, &c, limit: 1024)
            let tag = try readUInt8(d, &c)
            switch tag {
            case 1:
                let b = try readUInt8(d, &c)
                guard b <= 1 else { throw ValidationError("잘못된 불리언") }
                out[key] = (b == 1)
            case 2:
                out[key] = try readInt32(d, &c)
            case 3:
                out[key] = try readInt64(d, &c)
            case 4:
                out[key] = try readText(d, &c, limit: 1_048_576)
            default:
                throw ValidationError("알 수 없는 값 형식")
            }
        }
        return out
    }
}
