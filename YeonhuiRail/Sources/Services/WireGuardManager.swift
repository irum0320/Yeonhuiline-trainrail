import Foundation
import Network
import WireGuardBridge

enum VpnState: String, Equatable {
    case off = "꺼짐"
    case stopping = "종료 중"
    case starting = "시작 중"
    case active = "확인 중"
    case connected = "연결됨"
    case failed = "시작 실패"
    case revoked = "권한 해제됨"

    var isRunning: Bool {
        self == .starting || self == .active || self == .connected
    }
}

final class WireGuardManager: ObservableObject {
    @Published private(set) var state: VpnState = .off
    @Published private(set) var activeProfile: String = ""
    @Published private(set) var expectedIp: String = ""
    @Published private(set) var proxyPort: UInt16 = 0
    @Published private(set) var lastError: String = ""
    @Published private(set) var rxBytes: Int64 = 0
    @Published private(set) var txBytes: Int64 = 0

    private var startedAtMs: Int64 = 0
    private var confirmedAtUptime: TimeInterval = 0
    private var pollTimer: Timer?
    private let workQueue = DispatchQueue(label: "kr.co.fusionland.wg.engine")

    var isConfirmed: Bool {
        let age = ProcessInfo.processInfo.systemUptime - confirmedAtUptime
        return state == .connected && proxyPort > 0 && age >= 0 && age <= 5.0
    }

    func isConfirmed(profile: String) -> Bool {
        !profile.isEmpty && isConfirmed && activeProfile == profile
    }

    var isStopped: Bool {
        !state.isRunning && state != .stopping
    }

    var proxyConfiguration: ProxyConfiguration? {
        guard proxyPort > 0,
              let nwPort = NWEndpoint.Port(rawValue: proxyPort) else { return nil }
        let endpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)
        return ProxyConfiguration(httpCONNECTProxy: endpoint)
    }

    func start(entry: VpnEntry) {
        if state.isRunning && activeProfile == entry.name { return }
        stopSyncInternal()
        DispatchQueue.main.async {
            self.lastError = ""
            self.activeProfile = entry.name
            self.expectedIp = entry.expectedIp
            self.state = .starting
            self.proxyPort = 0
            self.confirmedAtUptime = 0
        }

        let conf = entry.profile
        let name = entry.name
        workQueue.async { [weak self] in
            guard let self else { return }
            var cBuf = Array(conf.utf8CString)
            let rawPtr = cBuf.withUnsafeMutableBufferPointer { WGStart($0.baseAddress) }
            defer { WGFreeString(rawPtr) }
            guard let rawPtr else {
                self.fail(message: "WireGuard 엔진 응답 없음")
                return
            }
            let jsonStr = String(cString: rawPtr)
            guard let data = jsonStr.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                self.fail(message: "WireGuard 응답 파싱 실패")
                return
            }
            let ok = obj["ok"] as? Bool ?? false
            if !ok {
                let errMsg = obj["error"] as? String ?? "WireGuard 시작 실패"
                self.fail(message: errMsg)
                return
            }
            let port = UInt16(obj["port"] as? Int ?? 0)
            let started = (obj["startedAtMs"] as? NSNumber)?.int64Value ?? Int64(Date().timeIntervalSince1970 * 1000)

            DispatchQueue.main.async {
                guard self.activeProfile == name else { return }
                self.proxyPort = port
                self.startedAtMs = started
                self.state = .active
                self.startPolling()
            }
        }
    }

    func stop() {
        guard state.isRunning || state == .stopping else { return }
        stopPolling()
        state = .stopping
        workQueue.async { [weak self] in
            WGStop()
            DispatchQueue.main.async {
                guard let self else { return }
                self.state = .off
                self.activeProfile = ""
                self.expectedIp = ""
                self.proxyPort = 0
                self.startedAtMs = 0
                self.confirmedAtUptime = 0
                self.rxBytes = 0
                self.txBytes = 0
            }
        }
    }

    private func stopSyncInternal() {
        stopPolling()
        workQueue.sync {
            WGStop()
        }
    }

    private func fail(message: String) {
        DispatchQueue.main.async {
            self.stopPolling()
            self.lastError = message
            self.state = .failed
            self.activeProfile = ""
            self.expectedIp = ""
            self.proxyPort = 0
            self.startedAtMs = 0
            self.confirmedAtUptime = 0
        }
    }

    private func startPolling() {
        stopPolling()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.sampleHandshake()
        }
        sampleHandshake()
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func sampleHandshake() {
        let started = startedAtMs
        workQueue.async { [weak self] in
            guard let self else { return }
            let rawPtr = WGStatusJSON()
            defer { WGFreeString(rawPtr) }
            guard let rawPtr else { return }
            let jsonStr = String(cString: rawPtr)
            guard let data = jsonStr.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let running = obj["running"] as? Bool ?? false
            let lastHs = (obj["lastHandshakeMs"] as? NSNumber)?.int64Value ?? 0
            let rx = (obj["rxBytes"] as? NSNumber)?.int64Value ?? 0
            let tx = (obj["txBytes"] as? NSNumber)?.int64Value ?? 0
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let ok = running && Boarding.recent(startedAtMs: started, lastHandshakeMs: lastHs, nowMs: nowMs)

            DispatchQueue.main.async {
                guard self.state.isRunning else { return }
                self.rxBytes = rx
                self.txBytes = tx
                if ok {
                    self.confirmedAtUptime = ProcessInfo.processInfo.systemUptime
                    self.state = .connected
                } else {
                    self.state = .active
                }
            }
        }
    }
}
