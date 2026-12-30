import XCTest
import MapKit
@testable import ConsumerStudy

final class StoreVisitTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var consent: Date { now.addingTimeInterval(-86400) }
    private var clear: [StoreVisit.Place] { [.init(.shopping, 9, fromFix: 7), .init(.other, 60, fromFix: 55)] }

    private func visit(_ seconds: Double = 900, endedAgo: Double? = nil, uncertainty: Double = 12) -> StoreVisit {
        let end = endedAgo.map { now.addingTimeInterval(-$0) }
        return StoreVisit(arrival: (end ?? now).addingTimeInterval(-seconds), departure: end, accuracy: uncertainty)
    }

    private func fix(_ distance: Double = 8, age: Double = 0, accuracy: Double = 9, speed: Double? = 0.3) -> StoreVisit.Fix {
        .init(time: now.addingTimeInterval(-age), accuracy: accuracy, distanceFromVisit: distance, speed: speed)
    }

    private func invites(_ stop: StoreVisit, _ reading: StoreVisit.Fix? = nil, _ places: [StoreVisit.Place]? = nil,
                         alerts: [Date] = []) -> Bool {
        stop.shouldInvite(at: now, enabledSince: consent, alerts: alerts, fix: reading, places: places ?? clear)
    }

    func testGroceryCafeAndRetailUseTheSameRulesAsRestaurantsWithoutBrandMatching() {
        for category in [MKPointOfInterestCategory.foodMarket, .cafe, .store, .restaurant, .bakery, .gasStation] {
            let match = StoreVisit.Place(StoreVisit.Place.kind(for: category), 6, fromFix: 7)
            XCTAssertTrue(invites(visit(900), fix(), [match]))
            XCTAssertTrue(invites(visit(endedAgo: 10), nil, [match]))
            XCTAssertFalse(invites(visit(90, endedAgo: 5), nil, [match]))
        }
        for category in [MKPointOfInterestCategory.hospital, .pharmacy, .school, .university, .police, .bank] {
            let neighbor = StoreVisit.Place(StoreVisit.Place.kind(for: category), 60)
            XCTAssertFalse(invites(visit(endedAgo: 10), nil, clear + [neighbor]))
        }
        XCTAssertEqual(StoreVisit.Place.kind(for: nil), .other)
        XCTAssertEqual(StoreVisit.Place.kind(for: .parking), .other)
    }

    func testChipotleAtTenMinutesWithCurrentLocationAndClearNeighbors() {
        XCTAssertEqual(visit(599).next(at: now, enabledSince: consent, alerts: []), .waitUntil(now.addingTimeInterval(1)))
        XCTAssertFalse(invites(visit(599), fix()))
        XCTAssertFalse(invites(visit(600), fix(age: 1)))
        XCTAssertTrue(invites(visit(600), fix()))
        XCTAssertTrue(invites(visit(900), fix()))
        XCTAssertTrue(invites(visit(900, endedAgo: 90)))
    }

    func testShortDriveByNeverMaturesByWaitingAfterExit() {
        XCTAssertFalse(invites(visit(20, endedAgo: 650)))
        XCTAssertFalse(invites(visit(599, endedAgo: 240)))
        XCTAssertTrue(invites(visit(600, endedAgo: 0)))
        XCTAssertFalse(invites(visit(900, endedAgo: 901)))
        XCTAssertFalse(invites(visit(900, endedAgo: -1)))
        XCTAssertFalse(invites(visit(4 * 3600)))
        XCTAssertFalse(invites(visit(4 * 3600, endedAgo: 0)))
    }

    func testArrivalAloneOrMovementCannotConfirmAnOngoingVisit() {
        XCTAssertFalse(invites(visit()))
        for reading in [fix(31), fix(age: 46), fix(age: -1), fix(accuracy: 26), fix(accuracy: -1),
                        fix(speed: 6), fix(.nan), fix(.infinity)] {
            XCTAssertFalse(invites(visit(), reading))
        }
        XCTAssertFalse(invites(visit(), fix(), [.init(.shopping, 5, fromFix: 31)]))
        XCTAssertFalse(invites(visit(), fix(), [.init(.shopping, 5, fromFix: 20), .init(.other, 55, fromFix: 22)]))
    }

    func testFreshFixMustAlsoBeClearOfSensitiveNeighbors() {
        let shop = StoreVisit.Place(.shopping, 8, fromFix: 12)
        let fresh = fix(20)
        XCTAssertTrue(invites(visit(), fresh, [shop, .init(.sensitive, 96, fromFix: 76)]))
        XCTAssertFalse(invites(visit(), fresh, [shop, .init(.sensitive, 95, fromFix: 75)]))
        XCTAssertFalse(invites(visit(), fresh, [shop, .init(.sensitive, 90, fromFix: 70)]))
        XCTAssertFalse(invites(visit(), fresh, [shop, .init(.sensitive, 65, fromFix: 85)]))
    }

    func testIgnoreAmbiguousShoppingCentersAndSensitiveNeighbors() {
        let stop = visit(endedAgo: 15)
        XCTAssertFalse(invites(stop, nil, []))
        XCTAssertFalse(invites(stop, nil, [.init(.shopping, 5), .init(.shopping, 18)]))
        XCTAssertFalse(invites(stop, nil, [.init(.other, 19), .init(.shopping, 5)]))
        XCTAssertFalse(invites(stop, nil, [.init(.shopping, 5), .init(.sensitive, 73)]))
        XCTAssertFalse(invites(stop, nil, [.init(.other, 2), .init(.shopping, 25)]))
        XCTAssertFalse(invites(stop, nil, [.init(.shopping, 31)]))
        XCTAssertFalse(invites(stop, nil, [.init(.shopping, .nan)]))
    }

    func testNoConsentNoKnownArrivalOrLowPrecisionNeverQueriesPlaces() {
        for stop in [visit(-1), visit(20, uncertainty: 36), visit(900, uncertainty: 0),
                     visit(900, uncertainty: .nan), StoreVisit(arrival: .distantPast, departure: now, accuracy: 5)] {
            XCTAssertEqual(stop.next(at: now, enabledSince: consent, alerts: []), .ignore)
        }
        XCTAssertEqual(visit(900).next(at: now, enabledSince: now.addingTimeInterval(-300), alerts: []), .ignore)
    }

    func testOnlyOneOfferPerStayAndThreeInARollingDay() {
        let previous = now.addingTimeInterval(-7200)
        XCTAssertFalse(invites(visit(9000, endedAgo: 0), alerts: [previous]))
        XCTAssertFalse(invites(visit(), fix(), alerts: [now.addingTimeInterval(-5300)]))
        XCTAssertTrue(invites(visit(), fix(), alerts: [previous]))
        let sent = [previous, now.addingTimeInterval(-18000), now.addingTimeInterval(-24000)]
        XCTAssertFalse(invites(visit(), fix(), alerts: sent))
        XCTAssertTrue(invites(visit(), fix(), alerts: [previous, sent[1], now.addingTimeInterval(-86401)]))
    }
}
