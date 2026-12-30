import Foundation
import MapKit

/// Deliberately has no merchant ID, coordinates, receipt or Codable conformance.
/// Only a notification date survives evaluation, to keep reminders infrequent.
struct StoreVisit {
    static let minimumMinutes = 10
    static let minimumStay = TimeInterval(minimumMinutes * 60)
    private static let longestStay: TimeInterval = 3 * 3600
    private static let deliveryWindow: TimeInterval = 15 * 60

    let arrival: Date
    let departure: Date?
    let accuracy: Double

    struct Fix {
        let time: Date
        let accuracy: Double
        let distanceFromVisit: Double
        let speed: Double?
    }

    struct Place {
        enum Kind { case shopping, other, sensitive }

        /// Classification takes a Maps category only. No brand or account is required.
        static func kind(for category: MKPointOfInterestCategory?) -> Kind {
            switch category {
            case .store, .foodMarket, .restaurant, .bakery, .cafe, .gasStation: .shopping
            case .hospital, .pharmacy, .school, .university, .police, .bank: .sensitive
            default: .other
            }
        }

        let kind: Kind
        let meters: Double
        /// Required for ongoing visits. A second fix must agree on the same shop.
        let fromFix: Double?

        init(_ kind: Kind, _ meters: Double, fromFix: Double? = nil) {
            self.kind = kind
            self.meters = meters
            self.fromFix = fromFix
        }
    }

    enum Next: Equatable { case ignore, waitUntil(Date), requestFix, lookup }

    func next(at now: Date, enabledSince: Date, alerts: [Date]) -> Next {
        let age = now.timeIntervalSince(arrival)
        guard arrival > .distantPast, arrival >= enabledSince, age.isFinite, age >= 0,
              accuracy.isFinite, accuracy > 0, accuracy <= 35,
              !alerts.contains(where: { $0 >= arrival || now.timeIntervalSince($0) < 90 * 60 }),
              alerts.filter({ now.timeIntervalSince($0) < 86400 }).count < 3 else { return .ignore }
        if let departure {
            let duration = departure.timeIntervalSince(arrival)
            guard (Self.minimumStay...Self.longestStay).contains(duration),
                  (0...Self.deliveryWindow).contains(now.timeIntervalSince(departure)) else { return .ignore }
            return .lookup
        }
        guard age <= Self.longestStay else { return .ignore }
        if age < Self.minimumStay { return .waitUntil(arrival.addingTimeInterval(Self.minimumStay)) }
        return .requestFix
    }

    func confirmsPresence(_ fix: Fix?, at now: Date) -> Bool {
        guard let fix else { return false }
        guard (0...45).contains(now.timeIntervalSince(fix.time)),
              fix.time.timeIntervalSince(arrival) >= Self.minimumStay,
              fix.accuracy.isFinite, fix.accuracy > 0, fix.accuracy <= 25,
              (0...30).contains(fix.distanceFromVisit) else { return false }
        if let speed = fix.speed, !(0...1.8).contains(speed) { return false }
        return true
    }

    /// Compare all nearby places, including non-retail neighbors. Filtering the
    /// search to restaurants alone would make a cafe next to a clinic look unique.
    func shouldInvite(at now: Date, enabledSince: Date, alerts: [Date], fix: Fix?, places: [Place]) -> Bool {
        switch next(at: now, enabledSince: enabledSince, alerts: alerts) {
        case .lookup: break
        case .requestFix: guard confirmsPresence(fix, at: now) else { return false }
        default: return false
        }
        guard places.allSatisfy({ $0.meters.isFinite && $0.meters >= 0 }),
              !places.contains(where: { $0.kind == .sensitive && $0.meters <= 75 }),
              let best = places.indices.min(by: { places[$0].meters < places[$1].meters }),
              places[best].kind == .shopping, places[best].meters <= 30 else { return false }
        // Require separation even at opposite edges of the reported uncertainty.
        let margin = max(18, 2 * accuracy)
        for index in places.indices where index != best {
            guard places[index].meters - places[best].meters > margin else { return false }
        }
        if departure == nil {
            guard let fix, let distance = places[best].fromFix, (0...30).contains(distance) else { return false }
            for index in places.indices where index != best {
                guard let other = places[index].fromFix, other.isFinite,
                      places[index].kind != .sensitive || other > 75,
                      other - distance > max(18, 2 * fix.accuracy) else { return false }
            }
        }
        return true
    }
}
