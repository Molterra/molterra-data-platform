import CoreLocation
import UserNotifications

/// Shows the system prompts. The demo records the answer only and never reads a location
/// or schedules a notification.
final class PermissionPrompts: NSObject, CLLocationManagerDelegate {
    private lazy var manager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        return manager
    }()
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

    func requestNotifications(_ answer: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { allowed, _ in
            DispatchQueue.main.async { answer(allowed) }
        }
    }
}
