import Foundation
import CoreLocation

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    @Published var authorizationStatus: CLAuthorizationStatus
    @Published var latestLocation: CLLocation?
    @Published var errorMessage: String = ""

    private var permissionCallback: ((Bool) -> Void)?
    private var oneShotCallback: ((Result<CLLocation, Error>) -> Void)?

    override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    func requestPermission(completion: @escaping (Bool) -> Void) {
        if isAuthorized {
            completion(true)
            return
        }
        if authorizationStatus == .denied || authorizationStatus == .restricted {
            completion(false)
            return
        }
        permissionCallback = completion
        manager.requestWhenInUseAuthorization()
    }

    func startUpdating() {
        errorMessage = ""
        guard isAuthorized else {
            manager.requestWhenInUseAuthorization()
            return
        }
        manager.startUpdatingLocation()
    }

    func stopUpdating() {
        manager.stopUpdatingLocation()
    }

    func captureOnce(completion: @escaping (Result<CLLocation, Error>) -> Void) {
        requestPermission { [weak self] allowed in
            guard let self else { return }
            guard allowed else {
                completion(.failure(ValidationError("현재 좌표를 확인하려면 앱의 위치 권한을 허용해 주세요.")))
                return
            }
            self.oneShotCallback = completion
            self.manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            self.authorizationStatus = manager.authorizationStatus
            if let cb = self.permissionCallback, manager.authorizationStatus != .notDetermined {
                self.permissionCallback = nil
                cb(self.isAuthorized)
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        DispatchQueue.main.async {
            self.latestLocation = loc
            self.errorMessage = ""
            if let cb = self.oneShotCallback {
                self.oneShotCallback = nil
                cb(.success(loc))
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async {
            self.errorMessage = "위치를 받을 수 없습니다."
            if let cb = self.oneShotCallback {
                self.oneShotCallback = nil
                cb(.failure(error))
            }
        }
    }
}
