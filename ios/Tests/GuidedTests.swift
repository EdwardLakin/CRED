import XCTest
@testable import InspectionCore

final class GuidedTests: XCTestCase {
    func forklift() -> Inspection {
        var job = Inspection(asset: "305", customer: "Demo", inspector: "Test")
        job.template = .forklift
        return job
    }
    func testEveryRequirementAndSignature() throws {
        var job = forklift()
        job.save(Finding(note: "Hydraulic Leaks"))
        XCTAssertEqual(job.missing.count, 5)
        for step in Step.allCases {
            job.sign(Data([1]))
            XCTAssertNil(job.signature)
            var entry = job.entry(step)
            entry.note = "Checked"
            job.save(entry)
        }
        XCTAssertFalse(job.reviewable)
        job.sign(Data())
        XCTAssertNil(job.signature)
        job.sign(Data([1]))
        job.approve()
        XCTAssertTrue(job.reviewed)
        let copy = try JSONDecoder().decode(Inspection.self, from: JSONEncoder().encode(job))
        XCTAssertEqual(job, copy)
        job.save(Finding(note: "Correction"))
        XCTAssertFalse(job.reviewed)
        XCTAssertNil(job.signature)
    }
    func testRoutingAndExplicitSave() {
        var job = forklift()
        let proposal = job.proposedFinding("Hydraulics, severity high, oil leak")
        XCTAssertEqual(proposal.step, .leaks)
        XCTAssertEqual(proposal.severity, .high)
        XCTAssertEqual(proposal.note, "oil leak")
        XCTAssertTrue(job.findings.isEmpty)
        job.save(proposal)
        let edit = job.proposedFinding("Hydraulic Leaks: at lift cylinder")
        XCTAssertEqual(edit.id, proposal.id)
        XCTAssertEqual(edit.note, "oil leak\nat lift cylinder")
        XCTAssertEqual(edit.severity, .high)
        XCTAssertEqual(job.findings.first, proposal)
        XCTAssertNil(job.proposedFinding("HydraulicsXYZ").step)
        XCTAssertNil(job.proposedFinding("Send the report").step)
        job.template = nil
        XCTAssertNil(job.proposedFinding("Hydraulics leak").step)
    }
    func testRecoveryIsolation() throws {
        let archive = Archive(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: archive.directory) }
        let job = forklift()
        try archive.write([job])
        let draft = Recovery(inspectionID: job.id, item: Finding(photoIDs: [UUID()], step: .plate), pendingSpeech: "rated capacity")
        try archive.checkpoint(draft)
        XCTAssertEqual(try archive.recover(job.id), draft)
        XCTAssertNil(try archive.recover(UUID()))
        XCTAssertEqual(try archive.load(), [job])
        try archive.clearDraft(job.id)
        XCTAssertNil(try archive.recover(job.id))
    }
    func testLegacyArchive() throws {
        let old = """
        {"asset":"42","id":"00000000-0000-0000-0000-000000000001","customer":"","inspector":"","date":0,"findings":[],"reviewed":false}
        """
        XCTAssertEqual(try JSONDecoder().decode(Inspection.self, from: Data(old.utf8)).kind, .general)
    }
}

extension GuidedTests {
    func testSeparateAccountsAndFiftyAttachments() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let scope = AccountScope(organizationID: UUID(), userID: UUID())
        let store = scope.archive(under: root)
        var job = forklift()
        let ids = (0..<50).map { _ in UUID() }
        job.save(Finding(note: "Check again", severity: .critical, photoIDs: ids, step: .forks))
        try store.write([job])
        XCTAssertThrowsError(try store.checkFiles(job))
        for (i, id) in ids.enumerated() { try Data([UInt8(i)]).write(to: store.photo(id)) }
        let reopened = scope.archive(under: root)
        let copy = try XCTUnwrap(reopened.load().first)
        XCTAssertEqual(copy, job)
        try reopened.checkFiles(copy)
        for (i, id) in copy.findings[0].photoIDs.enumerated() {
            XCTAssertEqual(try Data(contentsOf: reopened.photo(id)), Data([UInt8(i)]))
        }
        try Data().write(to: store.photo(ids[12]))
        XCTAssertThrowsError(try reopened.checkFiles(copy))
        for other in [AccountScope(organizationID: UUID(), userID: scope.userID),
                      AccountScope(organizationID: scope.organizationID, userID: UUID())] {
            XCTAssertTrue(try other.archive(under: root).load().isEmpty)
        }
        XCTAssertTrue(try Archive(directory: root).load().isEmpty)
    }
}
