import XCTest
@testable import InspectionCore

final class DashboardTests: XCTestCase {
    func testSetupValidationAndDefaults() throws {
        var setup = InspectionSetup(inspector: " Alex ")
        XCTAssertEqual(setup.template, .general)
        setup.asset = " \n"
        XCTAssertNil(setup.makeInspection())
        setup.asset = " Unit 305 "
        let job = try XCTUnwrap(setup.makeInspection())
        XCTAssertEqual(job.inspector, "Alex")
        XCTAssertEqual(job.customer, "")
        XCTAssertEqual(job.asset, "Unit 305")
        setup.inspector = ""
        XCTAssertTrue(setup.canStart)
        setup.template = .forklift
        XCTAssertNil(setup.makeInspection())
        setup.inspector = "Kim"
        XCTAssertEqual(setup.makeInspection()?.missing, Step.allCases)
    }

    func testSearchStatusAndOrder() throws {
        var first = Inspection(asset: "Tile", customer: "Baker", inspector: "Alex")
        first.save(Finding(note: "Cracked"))
        let signed = try XCTUnwrap(first.approvedCopy(inspector: "Alex", ink: Data([1]), confirmed: true))
        var second = Inspection(asset: "Unit 305", customer: "", inspector: "Kim")
        second.date = first.date.addingTimeInterval(30)
        second.template = .forklift
        let jobs = [signed, second]
        XCTAssertEqual(InspectionFilter.all.results(in: jobs, query: ""), [second,signed])
        for query in [" tile ", "BAKER", "alex"] {
            XCTAssertEqual(InspectionFilter.approved.results(in: jobs, query: query), [signed])
        }
        XCTAssertEqual(InspectionFilter.drafts.results(in: jobs, query: "forklift"), [second])
        XCTAssertTrue(InspectionFilter.approved.results(in: jobs, query: "305").isEmpty)
        var edited = signed
        edited.save(Finding(note: "Updated"))
        XCTAssertFalse(edited.isApproved)
    }

    func testMarkedCoverAndNoteOnly() {
        var job = Inspection(asset: "Rental", customer: "", inspector: "")
        job.save(Finding(note: "Notes"))
        XCTAssertNil(job.coverID)
        let original = UUID(), marked = UUID()
        var item = Finding(photoIDs: [original, UUID()])
        item.mark(original, copy: marked)
        job.save(item)
        XCTAssertEqual(job.coverID, marked)
    }

    func testWriteBeforeOpening() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var jobs = [Inspection(asset: "Existing", customer: "", inspector: "")]
        let new = Inspection(asset: "New", customer: "", inspector: "")
        let archive = Archive(directory: root)
        try archive.write(jobs)
        let blocked = Archive(directory: archive.index)
        XCTAssertThrowsError(try blocked.insert(new, into: &jobs))
        XCTAssertEqual(jobs.count, 1)
        XCTAssertEqual(try archive.load(), jobs)
        try archive.insert(new, into: &jobs)
        XCTAssertEqual(jobs.first, new)
        XCTAssertEqual(try archive.load(), jobs)
    }
}
