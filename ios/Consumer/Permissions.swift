import CoreLocation

/// Only a chosen shop reminder requests location. Never subscribe to location updates.
final class PermissionPrompts: NSObject, CLLocationManagerDelegate {
    static var currentLocation: Onboarding.Permission {
        switch CLLocationManager().authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return .allowed
        case .denied, .restricted: return .denied
        default: return .notAsked
        }
    }

    private lazy var manager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        return manager
    }()
    var precise: Bool { manager.accuracyAuthorization == .fullAccuracy }
    private var answer: ((Bool) -> Void)?

    func requestLocation(_ answer: @escaping (Bool) -> Void) {
        self.answer = answer
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            report()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus != .notDetermined { report() }
    }

    private func report() {
        let status = manager.authorizationStatus
        let allowed = status == .authorizedWhenInUse || status == .authorizedAlways
        DispatchQueue.main.async {
            self.answer?(allowed)
            self.answer = nil
        }
    }
}
