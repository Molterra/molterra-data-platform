import CoreLocation
import CryptoKit
import MapKit
import SwiftUI
import UserNotifications

/// The only persistent state is the device opt-in, its opaque owner, and a
/// bounded set of alert handles and send times. Never persist a CLVisit.
@MainActor
final class NearbyReminder: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    static let shared = NearbyReminder()
    private let center = UNUserNotificationCenter.current()
    private let manager = CLLocationManager()
    private let key = "consumer.visits.v1"
    @Published private var owner: Data?
    var canEnroll: Bool { owner != nil }
    private var revision = UUID()
    private var work: Task<Void, Never>?
    private var monitoring = false

    private struct Enrollment: Codable {
        let owner: Data
        var since: Date
        var requestedLocation = false
        var awaitingScope = false
        var alerts: [String: Date] = [:]
    }

    private var enrollment: Enrollment? {
        didSet {
            if let enrollment, let bytes = try? JSONEncoder().encode(enrollment) {
                UserDefaults.standard.set(bytes, forKey: key)
            } else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }

    enum State { case off, paused, enabling, location, notifications, on }
    @Published private(set) var state = State.off
    @Published var review = false
    var enabled: Bool { enrollment != nil && owner != nil }
    var status: String {
        switch state {
        case .off: "Off"
        case .paused: "Paused · Sign in again"
        case .enabling: "Setting up…"
        case .location: "Check location settings"
        case .notifications: "Check notification settings"
        case .on: "On this iPhone"
        }
    }

    private override init() {
        super.init()
        // Never convert a legacy one-shop permission into ongoing monitoring.
        for old in ["consumer.nearby.request", "consumer.nearby.installing"] {
            if let id = UserDefaults.standard.string(forKey: old) { remove([id]) }
            UserDefaults.standard.removeObject(forKey: old)
        }
        if let data = UserDefaults.standard.data(forKey: key) {
            enrollment = try? JSONDecoder().decode(Enrollment.self, from: data)
        }
        if enrollment?.awaitingScope == true { state = .paused }
        else { owner = enrollment?.owner }
        manager.delegate = self
    }

    /// Called on every launch, including a background launch for a visit.
    func restore() {
        guard enabled else { manager.stopMonitoringVisits(); return }
        Task { await refresh() }
    }

    func bind(to scope: Data?) {
        guard let scope else {
            // A failed identity lookup cannot authorize a new session. Pause
            // across launches until the same account can be verified again.
            revision = UUID()
            stop()
            if let ids = enrollment?.alerts.keys { remove(Array(ids)) }
            enrollment?.awaitingScope = true
            owner = nil
            state = enrollment == nil ? .off : .paused
            review = false
            return
        }
        let next = Data(SHA256.hash(data: Data("visit reminders".utf8) + scope))
        if let enrollment, enrollment.owner != next { cancel() }
        owner = next
        if enrollment?.awaitingScope == true {
            enrollment?.since = Date()
            enrollment?.awaitingScope = false
            restore()
        }
    }

    func signOut() {
        cancel()
        owner = nil
    }

    private var authorized: Bool {
        manager.authorizationStatus == .authorizedAlways && manager.accuracyAuthorization == .fullAccuracy
    }

    func enable() async {
        guard let owner, !enabled, state != .enabling else { return }
        let version = UUID()
        revision = version
        state = .enabling
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        guard version == revision, owner == self.owner else { return }
        enrollment = Enrollment(owner: owner, since: Date())
        await refresh()
    }

    func refresh() async {
        guard enabled else { return }
        let version = revision
        let settings = await center.notificationSettings()
        guard version == revision, enabled else { return }
        let canNotify = [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
        if canNotify && enrollment?.requestedLocation == false && UIApplication.shared.applicationState == .active &&
            [.notDetermined, .authorizedWhenInUse].contains(manager.authorizationStatus) {
            enrollment?.requestedLocation = true
            manager.requestAlwaysAuthorization()
        }
        if !canNotify || !authorized {
            stop()
            state = canNotify ? .location : .notifications
            return
        }
        if !monitoring {
            // A stop that began while access was blocked cannot count.
            if state == .location || state == .notifications { enrollment?.since = Date() }
            manager.startMonitoringVisits()
            monitoring = true
        }
        state = .on
    }

    private func stop() {
        monitoring = false
        manager.stopMonitoringVisits()
        work?.cancel()
        work = nil
    }

    func cancel() {
        revision = UUID()
        stop()
        if let enrollment { remove(Array(enrollment.alerts.keys)) }
        enrollment = nil
        state = .off
        review = false
    }

    private func remove(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func matches(_ id: String) -> Bool {
        guard enabled, let sent = enrollment?.alerts[id] else { return false }
        return (0..<86400).contains(Date().timeIntervalSince(sent))
    }

    func tapped(_ id: String, at date: Date) {
        // The review is manual and needs no further location access.
        guard matches(id) else { return }
        remove([id])
        review = (0..<86400).contains(Date().timeIntervalSince(date))
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if !authorized && monitoring {
            stop()
            state = .location
        }
        Task { await refresh() }
    }

    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        guard CLLocationCoordinate2DIsValid(visit.coordinate) else { return }
        let stop = StoreVisit(arrival: visit.arrivalDate,
                              departure: visit.departureDate == .distantFuture ? nil : visit.departureDate,
                              accuracy: visit.horizontalAccuracy)
        receive(stop, at: visit.coordinate)
    }

    private func receive(_ visit: StoreVisit, at coordinate: CLLocationCoordinate2D) {
        guard enabled, let enrollment, authorized else { return }
        work?.cancel()
        let version = revision
        work = Task {
            await refresh()
            guard !Task.isCancelled, version == revision, monitoring else { return }
            let step = visit.next(at: Date(), enabledSince: enrollment.since, alerts: Array(enrollment.alerts.values))
            switch step {
            case .ignore: return
            case .waitUntil(let deadline):
                // Never schedule an alert on elapsed time alone. If iOS suspends
                // us, a departure event can independently verify the whole stay.
                try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
            case .lookup, .requestFix: break
            }
            guard !Task.isCancelled, version == revision, monitoring else { return }
            let running = work
            var task = UIBackgroundTaskIdentifier.invalid
            @MainActor func finish() {
                if task != .invalid {
                    UIApplication.shared.endBackgroundTask(task)
                    task = .invalid
                }
            }
            task = UIApplication.shared.beginBackgroundTask(withName: "Check store visit") {
                running?.cancel()
                finish()
            }
            defer { finish() }
            await evaluate(visit, at: coordinate, version: version)
        }
    }

    private func evaluate(_ visit: StoreVisit, at coordinate: CLLocationCoordinate2D, version: UUID) async {
        guard enabled, let enrollment, authorized else { return }
        let recent = Array(enrollment.alerts.values)
        let step = visit.next(at: Date(), enabledSince: enrollment.since, alerts: recent)
        let origin = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        var current: CLLocation?
        var fix: StoreVisit.Fix?
        if step == .requestFix {
            guard let location = await VisitLocation().current() else { return }
            current = location
            fix = .init(time: location.timestamp, accuracy: location.horizontalAccuracy,
                        distanceFromVisit: origin.distance(from: location),
                        speed: location.speed < 0 ? nil : location.speed)
            guard visit.confirmsPresence(fix, at: Date()) else { return }
        } else if step != .lookup { return }

        guard !Task.isCancelled, authorized, monitoring, revision == version else { return }
        // A single radius lookup after the dwell gate. Include all categories
        // so another business at the same address can veto the match.
        let request = MKLocalPointsOfInterestRequest(center: coordinate, radius: 150)
        let search = MKLocalSearch(request: request)
        let response = await withTaskCancellationHandler {
            try? await search.start()
        } onCancel: {
            Task { @MainActor in search.cancel() }
        }
        guard let response, !Task.isCancelled else { return }
        let places = response.mapItems.map { item -> StoreVisit.Place in
            let point: CLLocation
            if #available(iOS 26, *) { point = item.location }
            else if let location = item.placemark.location { point = location }
            else { return .init(.other, .nan) }
            guard CLLocationCoordinate2DIsValid(point.coordinate) else { return .init(.other, .nan) }
            let kind = StoreVisit.Place.kind(for: item.pointOfInterestCategory)
            return .init(kind, point.distance(from: origin), fromFix: current.map { point.distance(from: $0) })
        }
        await invite(for: visit, fix: fix, places: places, version: version)
    }

    private func invite(for visit: StoreVisit, fix: StoreVisit.Fix?, places: [StoreVisit.Place], version: UUID) async {
        await refresh()
        let now = Date()
        guard !Task.isCancelled, revision == version, authorized, monitoring, var saved = enrollment,
              visit.shouldInvite(at: now, enabledSince: saved.since, alerts: Array(saved.alerts.values),
                                 fix: fix, places: places) else { return }
        let expired = saved.alerts.filter { now.timeIntervalSince($0.value) >= 86400 }
        remove(Array(expired.keys))
        for id in expired.keys { saved.alerts[id] = nil }

        let id = "consumer.visit." + UUID().uuidString
        saved.alerts[id] = now
        enrollment = saved
        let content = UNMutableNotificationContent()
        content.title = "Have a receipt?"
        content.body = "Made a purchase? Review an offer for \(SampleStudy.amount(SampleStudy.rewardCents)) in simulated credit."
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            if revision != version || !authorized || !monitoring {
                remove([id])
                self.enrollment?.alerts[id] = nil
            }
        } catch {
            self.enrollment?.alerts[id] = nil
        }
    }
}

struct NearbySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { scheme == .dark ? .mint : .brandGreen }
    @EnvironmentObject private var account: ParticipantAccount
    @ObservedObject private var nearby = NearbyReminder.shared
    @State private var decision: DecisionStart?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: -5) {
                        ForEach([BrandMark.Brand.target, .wholeFoods, .starbucks, .chipotle], id: \.rawValue) { brand in
                            BrandMark(brand: brand, size: 46)
                                .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color(uiColor: .systemBackground), lineWidth: 4))
                        }
                    }.padding(.top, 4).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        Heading("Receipt reminders")
                        Text("After \(StoreVisit.minimumMinutes) minutes at a store, café or restaurant, we’ll check for an offer.")
                            .font(.title3).foregroundStyle(Color.explanation).fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 17) {
                        detail("storefront", "Local shops and chains qualify automatically. You don’t need to pick stores.")
                        detail("clock", "We skip unclear visits. An alert may arrive after you leave.")
                        if nearby.state != .on {
                            detail("location", "Choose Always and Precise Location to detect visits even when the app is closed.")
                        }
                        detail("map", "Apple Maps checks the area. Molterra keeps no location history.")
                        detail("bell", "Up to three alerts a day. You can also find offers in Inbox without alerts.")
                    }
                    if !nearby.canEnroll {
                        Text("Sign in again to use reminders on this iPhone.").font(.subheadline)
                    } else if nearby.state == .location || nearby.state == .notifications {
                        Text(nearby.state == .location
                             ? "In Settings, choose Location → Always and turn on Precise Location."
                             : "In Settings, turn on notifications for Molterra Data.")
                            .font(.subheadline.weight(.medium))
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Link("Open Settings", destination: url).font(.headline).foregroundStyle(accent)
                        }
                    }
                    #if DEBUG
                    if account.demo {
                        Divider()
                        Button {
                            decision = .sampleVisit
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "receipt").font(.title2).frame(width: 36).foregroundStyle(accent).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Preview a receipt offer").font(.headline)
                                    Text("15-minute sample · No location needed").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary).accessibilityHidden(true)
                            }.frame(minHeight: 48).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("demoNearby")
                    }
                    #endif
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.bottom, 18)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if nearby.state == .on {
                        Label("Automatic reminders on", systemImage: "checkmark.circle.fill")
                            .font(.headline).foregroundStyle(accent)
                        Text("If iOS asks again, choose Always Allow.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if nearby.enabled || nearby.state == .paused {
                        Action("Turn off reminders", secondary: true) { nearby.cancel() }
                            .accessibilityIdentifier("disableVisits")
                    } else {
                        Action(nearby.state == .enabling ? "Setting up…" : "Turn on automatic reminders") {
                            Task { await nearby.enable() }
                        }.disabled(nearby.state == .enabling || !nearby.canEnroll).accessibilityIdentifier("enableVisits")
                    }
                }.padding(.horizontal, 22).padding(.vertical, 12).background(Color(uiColor: .systemBackground))
            }
            .toolbar { Button("Done") { dismiss() } }
        }.tint(.primary)
        .task(id: phase) { if phase == .active { await nearby.refresh() } }
        .sheet(item: $decision) { DecisionSheet(start: $0) }
        .onChange(of: nearby.review, initial: true) { openReminder() }
        .onChange(of: decision?.id) { openReminder() }
    }

    private func detail(_ symbol: String, _ line: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(accent).accessibilityHidden(true)
            Text(line).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func openReminder() {
        guard nearby.review, decision == nil else { return }
        nearby.review = false
        decision = .nearby
    }
}
