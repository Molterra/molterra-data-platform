import CoreLocation

enum PermissionPrompts {
    static var currentLocation: Onboarding.Permission {
        switch CLLocationManager().authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return .allowed
        case .denied, .restricted: return .denied
        default: return .notAsked
        }
    }
}

/// One location request to verify that an ongoing visit is still in progress.
/// A late response belongs to its own request, never to a subsequent visit.
@MainActor
final class VisitLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var result: CheckedContinuation<CLLocation?, Never>?
    private var timeout: Task<Void, Never>?

    func current() async -> CLLocation? {
        guard !Task.isCancelled, manager.authorizationStatus == .authorizedAlways,
              manager.accuracyAuthorization == .fullAccuracy else { return nil }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                result = continuation
                manager.delegate = self
                manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
                manager.requestLocation()
                timeout = Task {
                    try? await Task.sleep(for: .seconds(12))
                    if !Task.isCancelled { finish(nil) }
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(nil) }
        }
    }

    private func finish(_ fix: CLLocation?) {
        timeout?.cancel()
        timeout = nil
        manager.delegate = nil
        manager.stopUpdatingLocation()
        result?.resume(returning: fix)
        result = nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(nil)
    }
}
