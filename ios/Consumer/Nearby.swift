import CoreLocation
import MapKit
import SwiftUI
import UserNotifications

/// iOS owns one pending boundary. No location delegate, background mode,
/// place list, or visit log. Keep only a revocable, random request ID.
@MainActor
final class NearbyReminder: ObservableObject {
    static let shared = NearbyReminder()
    private let center = UNUserNotificationCenter.current()
    private let key = "consumer.nearby.request"
    private let pendingKey = "consumer.nearby.installing"
    private var revision = UUID()
    private var installing: String?

    private init() {
        // A force quit during replacement can leave the new request in iOS.
        // Keep the old handle until the new one is committed.
        if let pending = UserDefaults.standard.string(forKey: pendingKey) {
            if pending != current { remove(pending) }
            UserDefaults.standard.removeObject(forKey: pendingKey)
        }
    }
    @Published private(set) var scheduled = false
    @Published var review = false

    private var current: String? { UserDefaults.standard.string(forKey: key) }

    func matches(_ id: String) -> Bool { current == id }

    func refresh() async {
        guard let id = current else { scheduled = false; return }
        let requests = await center.pendingNotificationRequests()
        if current == id { scheduled = requests.contains { $0.identifier == id } }
    }

    func cancel() {
        revision = UUID()
        if let installing { remove(installing) }
        if let id = current { remove(id) }
        UserDefaults.standard.removeObject(forKey: key)
        scheduled = false
        review = false
    }

    private func remove(_ id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    func tapped(_ id: String, at date: Date) {
        guard matches(id) else { return }
        cancel()
        review = (0..<86400).contains(Date().timeIntervalSince(date))
    }

    func schedule(_ coordinate: CLLocationCoordinate2D) async throws {
        guard CLLocationCoordinate2DIsValid(coordinate),
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { throw AccountError.unavailable }
        guard installing == nil else { throw AccountError.unavailable }
        let version = revision
        let id = "consumer.nearby." + UUID().uuidString
        let region = CLCircularRegion(center: coordinate, radius: 150, identifier: id)
        region.notifyOnEntry = false
        region.notifyOnExit = true
        let content = UNMutableNotificationContent()
        content.title = "Have a receipt?"
        content.body = "Review a purchase category for a possible \(SampleStudy.amount(SampleStudy.rewardCents)) in simulated credit."
        content.sound = .default
        let trigger = UNLocationNotificationTrigger(region: region, repeats: false)
        installing = id
        UserDefaults.standard.set(id, forKey: pendingKey)
        defer {
            installing = nil
            UserDefaults.standard.removeObject(forKey: pendingKey)
        }
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            guard version == revision else { throw CancellationError() }
        } catch {
            remove(id)
            throw error
        }
        if let old = current { remove(old) }
        UserDefaults.standard.set(id, forKey: key)
        scheduled = true
    }
}

struct NearbySheet: View {
    let zip: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var account: ParticipantAccount
    @ObservedObject private var nearby = NearbyReminder.shared
    @State private var prompts = PermissionPrompts()
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var place: Place?
    @State private var searching = false
    @State private var waiting = false
    @State private var message: String?
    @State private var needsSettings = false
    @State private var decision: DecisionStart?
    @FocusState private var typing: Bool

    private struct Place: Identifiable {
        let id = UUID()
        let name: String
        let address: String
        let coordinate: CLLocationCoordinate2D
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Heading("Receipt reminders")
                    if nearby.scheduled {
                        Label("One reminder scheduled", systemImage: "checkmark.circle.fill")
                            .font(.headline).foregroundStyle(Color.brandGreen)
                        Text("Your iPhone will remind you once after you leave the selected area. You can cancel it or choose a different spot.")
                        Button("Cancel reminder", role: .destructive) {
                            nearby.cancel()
                            message = nil
                        }.frame(minHeight: 44)
                        Divider()
                    }
                    if let place {
                        confirmation(place)
                    } else {
                        search
                    }
                    if let message { Text(message).font(.subheadline).foregroundStyle(Color.explanation) }
                    if needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                        Link("Open iPhone Settings", destination: url).font(.headline)
                    }
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar { Button("Done") { dismiss() } }
            .disabled(waiting)
        }
        .tint(.primary)
        .interactiveDismissDisabled(waiting)
        .task(id: phase) { if phase == .active { await nearby.refresh() } }
        .sheet(item: $decision) { DecisionSheet(start: $0) }
        .onChange(of: nearby.review, initial: true) { openReminder() }
        .onChange(of: decision?.id) { openReminder() }
        .onChange(of: waiting) { openReminder() }
    }

    private func openReminder() {
        guard nearby.review, decision == nil, !waiting else { return }
        nearby.review = false
        decision = .nearby
    }

    private var search: some View {
        Group {
            Text("Pick a shop. Your iPhone can remind you to check your receipt when you leave.")
                .font(.title3).tracking(-0.4).foregroundStyle(Color.explanation)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Shop and city", text: $query).focused($typing)
                    .submitLabel(.search).onSubmit { find(query) }
                Button { find(query) } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title).foregroundStyle(Color.brandGreen)
                }.accessibilityLabel("Search places").disabled(query.isEmpty)
            }.padding(12).background(Color.tile, in: RoundedRectangle(cornerRadius: 16))
            Text("Searches use Apple Maps\(zip.map { " near ZIP \($0)" } ?? ""). Molterra gets no location history.")
                .font(.footnote).foregroundStyle(.secondary)
            if searching { ProgressView("Finding places…") }
            else if results.isEmpty {
                VStack(spacing: 0) {
                    suggestion(.chipotle, "Chipotle")
                    Divider()
                    suggestion(.starbucks, "Starbucks")
                    Divider()
                    suggestion(.wholeFoods, "Whole Foods")
                }
            } else {
                ForEach(results) { result in
                    Button {
                        message = nil
                        place = result
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(result.name).font(.headline)
                            Text(result.address).font(.subheadline).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, minHeight: 50, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).multilineTextAlignment(.leading)
                    Divider()
                }
            }
            if account.demo {
                Button("Try a Chipotle receipt") { decision = .sampleLunch }
                    .font(.headline).frame(minHeight: 44).accessibilityIdentifier("demoNearby")
                Text("Preview a sample purchase without sharing your location.").font(.footnote).foregroundStyle(.secondary)
            }
        }.disabled(searching)
    }

    private func suggestion(_ brand: BrandMark.Brand, _ name: String) -> some View {
        Button { find(name) } label: {
            HStack(spacing: 12) {
                BrandMark(brand: brand, size: 36)
                Text(name).font(.headline)
                Spacer()
                Image(systemName: "arrow.up.left").foregroundStyle(.secondary)
            }.frame(minHeight: 60).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func find(_ name: String) {
        let term = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, !searching else { return }
        query = term
        typing = false
        results = []
        searching = true
        message = nil
        #if DEBUG && targetEnvironment(simulator)
        if account.demo && ProcessInfo.processInfo.arguments.contains("--sample-map-search") {
            results = [Place(name: term, address: "Sample area · Simulator only",
                             coordinate: .init(latitude: 37.3349, longitude: -122.0090))]
            searching = false
            return
        }
        #endif
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = [term, zip].compactMap { $0 }.joined(separator: " ")
        request.resultTypes = .pointOfInterest
        Task {
            defer { searching = false }
            do {
                let response = try await MKLocalSearch(request: request).start()
                results = response.mapItems.prefix(8).compactMap { item in
                    guard let name = item.name else { return nil }
                    if #available(iOS 26.0, *) {
                        return Place(name: name, address: item.address?.fullAddress ?? "", coordinate: item.location.coordinate)
                    }
                    return Place(name: name, address: item.placemark.title ?? "", coordinate: item.placemark.coordinate)
                }
                if results.isEmpty { message = "Try a shop name and city." }
            } catch { message = "Couldn’t find that shop. Check your connection or try a street and city." }
        }
    }

    @ViewBuilder private func confirmation(_ selection: Place) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(selection.name).font(.title2.bold())
            Text(selection.address).foregroundStyle(.secondary)
        }
        Map(initialPosition: .region(MKCoordinateRegion(center: selection.coordinate, latitudinalMeters: 720,
                                                        longitudinalMeters: 720)), interactionModes: []) {
            MapCircle(center: selection.coordinate, radius: 150)
                .foregroundStyle(Color.brandGreen.opacity(0.16)).stroke(Color.brandGreen, lineWidth: 1)
            Marker(selection.name, coordinate: selection.coordinate).tint(Color.brandGreen)
        }.frame(height: 176).clipShape(RoundedRectangle(cornerRadius: 18))
        Text("iPhone checks when you leave this 150 m area, even with Molterra closed. Nearby shops can trigger it too.")
        Text("This needs notifications and Precise Location while using the app. iOS checks the boundary. You can review a purchase in Inbox without either permission.")
            .font(.subheadline).foregroundStyle(.secondary)
        if waiting { ProgressView() }
        Action(nearby.scheduled ? "Replace reminder" : "Remind me when I leave") { request(selection) }
        Button("Choose a different shop") { place = nil; message = nil; needsSettings = false }
            .frame(maxWidth: .infinity, minHeight: 44)
    }

    private func request(_ selection: Place) {
        waiting = true
        needsSettings = false
        message = nil
        let session = account.historySession
        prompts.requestLocation { allowed in
            Task { @MainActor in
                defer { waiting = false }
                do {
                    guard session == account.historySession else { return }
                    guard allowed, prompts.precise, try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
                        message = "Allow Precise Location and notifications in Settings to use this reminder."
                        needsSettings = true
                        return
                    }
                    guard session == account.historySession else { return }
                    try await nearby.schedule(selection.coordinate)
                    place = nil
                    results = []
                    query = ""
                } catch { message = "Couldn’t schedule the reminder. You can review a receipt in Inbox." }
            }
        }
    }
}
