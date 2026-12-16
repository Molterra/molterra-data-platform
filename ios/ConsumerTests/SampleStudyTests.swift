import Foundation
import XCTest
@testable import ConsumerStudy

final class SampleStudyTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func connectedStudy() -> SampleStudy {
        var study = SampleStudy()
        study.connect(at: start)
        return study
    }

    func testOnlyAnOpenOfferCanBeDecided() {
        var study = SampleStudy()
        study.decide(.accept(.other), at: start)
        XCTAssertEqual(study.status(at: start), .empty)
        study.connect(at: start)
        study.connect(at: start.addingTimeInterval(60))
        let expiry = start.addingTimeInterval(86_400)
        XCTAssertEqual(study.expiresAt, expiry)
        XCTAssertEqual(study.status(at: expiry.addingTimeInterval(-1)), .pending)
        XCTAssertEqual(study.status(at: expiry), .expired)
        study.decide(.accept(.dining), at: expiry)
        study.decide(.decline, at: expiry.addingTimeInterval(1))
        XCTAssertNil(study.receipt)
    }

    func testRewindingClockDoesNotReopenAnExpiredCheckout() {
        var study = connectedStudy()
        study.purge(at: start.addingTimeInterval(86_400))
        study.decide(.accept(.other), at: start)
        XCTAssertEqual(study.status(at: start), .expired)
        XCTAssertNil(study.receipt)
    }

    func testAcceptanceSurvivesRetriesAndDisconnectWithOneBalancedCredit() throws {
        var study = connectedStudy()
        study.decide(.accept(.groceries), at: start)
        let retry = start.addingTimeInterval(60)
        study.decide(.accept(.groceries), at: retry)
        study.decide(.accept(.transport), at: retry)
        study.decide(.decline, at: retry)
        study.disconnect()
        let receipt = try XCTUnwrap(study.receipt)
        XCTAssertEqual(receipt.decidedAt, start)
        XCTAssertEqual(receipt.participantCents, 25)
        XCTAssertEqual(receipt.participantCents + receipt.researchCents, 0)
        XCTAssertEqual(study.category(at: retry), .groceries)
        XCTAssertEqual(study.status(at: start.addingTimeInterval(86_400)), .accepted)
    }

    func testDeclineRemainsFinalWithoutSharingOrCredit() throws {
        var study = connectedStudy()
        study.decide(.decline, at: start)
        let retry = start.addingTimeInterval(1)
        study.decide(.decline, at: retry)
        study.decide(.accept(.other), at: retry)
        let receipt = try XCTUnwrap(study.receipt)
        XCTAssertEqual(study.status(at: retry), .declined)
        XCTAssertEqual(receipt.decidedAt, start)
        XCTAssertNil(study.category(at: retry))
        XCTAssertEqual(receipt.participantCents, 0)
        XCTAssertEqual(receipt.researchCents, 0)
    }

    func testDisconnectWithdrawsPendingOfferPermanently() {
        var study = connectedStudy()
        study.disconnect()
        study.connect(at: start)
        study.decide(.accept(.other), at: start)
        XCTAssertFalse(study.linked)
        XCTAssertEqual(study.status(at: start), .withdrawn)
        XCTAssertNil(study.receipt)
    }

    func testRemovalKeepsCreditAndRejectsReplay() {
        var study = connectedStudy()
        study.decide(.accept(.dining), at: start)
        study.removeCategory()
        study.removeCategory()
        study.decide(.accept(.dining), at: start)
        XCTAssertNil(study.category(at: start))
        XCTAssertEqual(study.receipt?.participantCents, 25)
        XCTAssertEqual(study.status(at: start), .accepted)
    }

    func testRetentionStartsAtDecisionAndPurgeSurvivesClockRollback() {
        var study = connectedStudy()
        let decision = start.addingTimeInterval(3600)
        study.decide(.accept(.transport), at: decision)
        let deadline = decision.addingTimeInterval(30 * 86_400)
        let before = deadline.addingTimeInterval(-1)
        study.purge(at: before)
        XCTAssertEqual(study.category(at: before), .transport)
        XCTAssertNil(study.category(at: deadline))
        study.purge(at: deadline)
        study.decide(.accept(.transport), at: decision)
        XCTAssertNil(study.category(at: before))
        XCTAssertEqual(study.receipt?.participantCents, 25)
    }

    func testFreshSessionHasNoPriorOfferOrCredit() {
        var first = connectedStudy()
        first.decide(.accept(.other), at: start)
        var second = SampleStudy()
        XCTAssertFalse(second.linked)
        XCTAssertNil(second.receipt)
        XCTAssertNil(second.category(at: start))
        XCTAssertEqual(second.status(at: start), .empty)
        second.connect(at: start)
        second.decide(.decline, at: start)
        XCTAssertEqual(second.status(at: start), .declined)
        XCTAssertEqual(first.category(at: start), .other)
    }
}
