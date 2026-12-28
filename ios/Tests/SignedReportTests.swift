import XCTest
@testable import InspectionCore

final class SignedReportTests: XCTestCase {
    private let ink = Data([1, 2])
    private func fixture() throws -> (Inspection, WebSnapshot, SignedReceipt) {
        var job = Inspection(asset: "Loader", customer: "Demo", inspector: "Alex")
        job.save(Finding(note: "Check hose"))
        let remote = WebSnapshot(id: job.id, title: job.asset, customer: job.customer, date: 1,
                                 items: job.webItems, revision: "v1")
        job.web = remote
        let signed = try XCTUnwrap(job.approvedCopy(inspector: "Alex", ink: ink, confirmed: true))
        let receipt = SignedReceipt(id: try XCTUnwrap(signed.signature?.copyID), revision: "v1", signer: "Alex",
                                    signedAt: 1234, pdfHash: "pdf", inkHash: "ink", pdfSize: 10, inkSize: ink.count)
        return (signed, remote, receipt)
    }

    func testRelaunchAndLostAcknowledgement() throws {
        let (signed, original, receipt) = try fixture()
        let pending = try JSONDecoder().decode(Inspection.self, from: JSONEncoder().encode(signed))
        XCTAssertTrue(pending.needsSync)
        XCTAssertEqual(try pending.approvalTransfer(remote: original), .publish)
        var remote = original
        remote.approval = receipt
        XCTAssertEqual(try pending.approvalTransfer(remote: remote), .none)
        let acknowledged = try pending.accepting(remote)
        XCTAssertFalse(acknowledged.needsSync)
        XCTAssertThrowsError(try acknowledged.approvalTransfer(remote: original))
    }

    func testRestoreRequiresSameEvidenceAndCompleteInk() throws {
        let (signed, original, receipt) = try fixture()
        var remote = original
        remote.approval = receipt
        let seed = Inspection(id: signed.id, asset: signed.asset, customer: signed.customer, inspector: "")
        var restored = try seed.accepting(remote)
        var prior = restored
        prior.web = nil
        XCTAssertEqual(try prior.approvalTransfer(remote: remote), .restore(receipt))
        XCTAssertThrowsError(try restored.restoreApproval(receipt, ink: Data()))
        try restored.restoreApproval(receipt, ink: ink)
        XCTAssertEqual(restored.signature?.copyID, receipt.id)
        XCTAssertTrue(restored.isApproved)
        XCTAssertFalse(restored.needsSync)
        restored.save(Finding(note: "New finding"))
        XCTAssertFalse(restored.isApproved)
        XCTAssertThrowsError(try restored.restoreApproval(receipt, ink: ink))
    }

    func testOtherPhoneSignedDuringOfflineEdit() throws {
        let (signed, original, receipt) = try fixture()
        var remote = original
        remote.approval = receipt
        var other = try XCTUnwrap(signed.approvedCopy(inspector: "Pat", ink: ink, confirmed: true))
        XCTAssertThrowsError(try other.approvalTransfer(remote: remote))
        other.save(Finding(note: "Offline edit"))
        XCTAssertThrowsError(try other.syncPlan(against: remote))
    }

    func testStaleReceiptAndMissingService() throws {
        let (signed, original, receipt) = try fixture()
        var remote = original
        remote.revision = nil
        XCTAssertThrowsError(try signed.approvalTransfer(remote: remote))
        remote.revision = "v2"
        remote.approval = receipt
        XCTAssertThrowsError(try signed.approvalTransfer(remote: remote))
    }
}
