import XCTest
@testable import InspectionCore

final class ApprovalTests: XCTestCase {
    private func rental() -> Inspection {
        var job = Inspection(asset: "Rental inspection", customer: "", inspector: "")
        job.save(Finding(note: "Cracked tile near tub.", photoIDs: [UUID(), UUID(), UUID()], name: "Bathroom flooring"))
        job.save(Finding(note: "Drip under drain.", photoIDs: [UUID(), UUID()], name: "Kitchen sink"))
        job.save(Finding(note: "Minor scuff on trim.", photoIDs: [UUID()], name: "Entry door"))
        return job
    }

    func testSummaryKeepsFormsSeparate() {
        var job = rental()
        XCTAssertEqual(job.itemSummary, "3 items · 6 photos")
        job.save(Finding(photoIDs: [UUID()], isForm: true))
        XCTAssertEqual(job.itemSummary, "4 items · 6 photos · 1 form page")
    }

    func testApprovalRequiresConsentAndSignature() throws {
        let job = rental()
        XCTAssertNil(job.approvedCopy(inspector: "  ", ink: Data([1]), confirmed: true))
        XCTAssertNil(job.approvedCopy(inspector: "Alex", ink: Data(), confirmed: true))
        XCTAssertNil(job.approvedCopy(inspector: "Alex", ink: Data([1]), confirmed: false))
        let approved = try XCTUnwrap(job.approvedCopy(inspector: " Alex ", ink: Data([1]), confirmed: true))
        XCTAssertTrue(approved.reviewed)
        XCTAssertEqual(approved.inspector, "Alex")
        XCTAssertFalse(job.reviewed)
        let draft = approved.approvalDraft(inspector: "Other")
        XCTAssertFalse(draft.reviewed)
        XCTAssertNil(draft.signature)
        XCTAssertEqual(approved.signature?.image, Data([1]))
    }

    func testOrderPersistsAndInvalidatesApproval() throws {
        var job = try XCTUnwrap(rental().approvedCopy(inspector: "Alex", ink: Data([1]), confirmed: true))
        let ordered = Array(job.findings.reversed())
        job.reorder([ordered[0], ordered[0], ordered[1]])
        XCTAssertTrue(job.reviewed)
        job.reorder(ordered)
        let loaded = try JSONDecoder().decode(Inspection.self, from: JSONEncoder().encode(job))
        XCTAssertFalse(loaded.reviewed)
        XCTAssertNil(loaded.signature)
        XCTAssertEqual(loaded.findings, ordered)
    }

    func testGuidedApprovalBeforeAndAfterChecks() {
        var job = rental()
        job.template = .forklift
        XCTAssertFalse(job.readyForApproval)
        XCTAssertNil(job.approvedCopy(inspector: "Alex", ink: Data([1]), confirmed: true))
        for step in Step.allCases { job.save(Finding(note: "Checked", step: step)) }
        XCTAssertTrue(job.readyForApproval)
        XCTAssertFalse(job.reviewable)
        XCTAssertEqual(job.approvedCopy(inspector: "Alex", ink: Data([1]), confirmed: true)?.reviewed, true)
    }
}
