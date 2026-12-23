import Foundation
import CoreLocation
import UIKit

enum GeoErrorCode: Int {
    case permissionDenied = 1
    case positionUnavailable = 2
    case timeout = 3
}

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    @Published var authorizationStatus: CLAuthorizationStatus
    @Published var latestLocation: CLLocation?
    @Published var errorMessage: String = ""

    private var permissionCallbacks: [(Bool) -> Void] = []

    private struct OneShotRequest {
        let id: UUID
        let completion: (Result<CLLocation, GeoBridgeError>) -> Void
        var timer: Timer?
    }

    struct GeoBridgeError: LocalizedError {
        let code: GeoErrorCode
        let message: String
        var errorDescription: String? { message }
    }

    private var oneShots: [UUID: OneShotRequest] = [:]
    private var watchers: [String: (Result<CLLocation, GeoBridgeError>) -> Void] = [:]
    private var manualUpdating: Bool = false

    override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func requestPermission(completion: @escaping (Bool) -> Void) {
        if isAuthorized {
            completion(true)
            return
        }
        if isDenied {
            completion(false)
            return
        }
        permissionCallbacks.append(completion)
        manager.requestWhenInUseAuthorization()
    }

    func startUpdating() {
        errorMessage = ""
        manualUpdating = true
        guard isAuthorized else {
            if !isDenied { manager.requestWhenInUseAuthorization() }
            return
        }
        syncUpdatingState()
    }

    func stopUpdating() {
        manualUpdating = false
        syncUpdatingState()
    }

    func captureOnce(completion: @escaping (Result<CLLocation, Error>) -> Void) {
        requestPosition(timeout: 12.0, maximumAge: 5.0) { result in
            switch result {
            case .success(let loc):
                completion(.success(loc))
            case .failure(let err):
                completion(.failure(err))
            }
        }
    }

    func requestPosition(
        timeout: TimeInterval = 12.0,
        maximumAge: TimeInterval = 10.0,
        completion: @escaping (Result<CLLocation, GeoBridgeError>) -> Void
    ) {
        requestPermission { [weak self] allowed in
            guard let self else { return }
            guard allowed else {
                completion(.failure(GeoBridgeError(code: .permissionDenied, message: "현재 좌표를 확인하려면 앱의 위치 권한을 허용해 주세요.")))
                return
            }
            if maximumAge > 0, let cached = self.latestLocation,
               cached.horizontalAccuracy >= 0,
               abs(cached.timestamp.timeIntervalSinceNow) <= maximumAge {
                completion(.success(cached))
                return
            }
            let reqId = UUID()
            let clampedTimeout = max(2.0, min(timeout, 30.0))
            let timer = Timer.scheduledTimer(withTimeInterval: clampedTimeout, repeats: false) { [weak self] _ in
                guard let self, let pending = self.oneShots.removeValue(forKey: reqId) else { return }
                self.syncUpdatingState()
                pending.completion(.failure(GeoBridgeError(code: .timeout, message: "위치 확인 시간이 지났습니다. 실외나 창가에서 다시 시도해 주세요.")))
            }
            self.oneShots[reqId] = OneShotRequest(id: reqId, completion: completion, timer: timer)
            self.syncUpdatingState()
        }
    }

    func addWatcher(id: String, callback: @escaping (Result<CLLocation, GeoBridgeError>) -> Void) {
        requestPermission { [weak self] allowed in
            guard let self else { return }
            guard allowed else {
                callback(.failure(GeoBridgeError(code: .permissionDenied, message: "위치 권한이 거부되어 있습니다.")))
                return
            }
            self.watchers[id] = callback
            self.syncUpdatingState()
            if let cached = self.latestLocation,
               cached.horizontalAccuracy >= 0,
               abs(cached.timestamp.timeIntervalSinceNow) <= 30.0 {
                callback(.success(cached))
            }
        }
    }

    func removeWatcher(id: String) {
        watchers.removeValue(forKey: id)
        syncUpdatingState()
    }

    func removeWatchers(withPrefix prefix: String) {
        for key in watchers.keys where key.hasPrefix(prefix) {
            watchers.removeValue(forKey: key)
        }
        syncUpdatingState()
    }

    private func syncUpdatingState() {
        let shouldRun = isAuthorized && (manualUpdating || !oneShots.isEmpty || !watchers.isEmpty)
        if shouldRun {
            manager.startUpdatingLocation()
        } else {
            manager.stopUpdatingLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            self.authorizationStatus = manager.authorizationStatus
            if manager.authorizationStatus != .notDetermined {
                let cbs = self.permissionCallbacks
                self.permissionCallbacks.removeAll()
                let allowed = self.isAuthorized
                for cb in cbs { cb(allowed) }
                if !allowed {
                    let err = GeoBridgeError(code: .permissionDenied, message: "위치 권한을 허용해 주세요.")
                    let pending = Array(self.oneShots.values)
                    self.oneShots.removeAll()
                    for req in pending {
                        req.timer?.invalidate()
                        req.completion(.failure(err))
                    }
                    let activeWatchers = Array(self.watchers.values)
                    for w in activeWatchers { w(.failure(err)) }
                }
                self.syncUpdatingState()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last(where: { $0.horizontalAccuracy >= 0 }) ?? locations.last else { return }
        DispatchQueue.main.async {
            self.latestLocation = loc
            self.errorMessage = ""

            if !self.oneShots.isEmpty {
                let pending = Array(self.oneShots.values)
                self.oneShots.removeAll()
                for req in pending {
                    req.timer?.invalidate()
                    req.completion(.success(loc))
                }
            }
            for cb in self.watchers.values {
                cb(.success(loc))
            }
            self.syncUpdatingState()
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let clErr = error as? CLError
        // kCLErrorLocationUnknown is transient while GPS warms up; keep waiting until fix or timeout
        if clErr?.code == .locationUnknown {
            return
        }
        DispatchQueue.main.async {
            let code: GeoErrorCode = (clErr?.code == .denied) ? .permissionDenied : .positionUnavailable
            let msg = (code == .permissionDenied) ? "위치 권한을 확인하세요." : "현재 위치를 받을 수 없습니다."
            self.errorMessage = msg
            let bridgeErr = GeoBridgeError(code: code, message: msg)
            if !self.oneShots.isEmpty {
                let pending = Array(self.oneShots.values)
                self.oneShots.removeAll()
                for req in pending {
                    req.timer?.invalidate()
                    req.completion(.failure(bridgeErr))
                }
            }
            for cb in self.watchers.values {
                cb(.failure(bridgeErr))
            }
            self.syncUpdatingState()
        }
    }
}
