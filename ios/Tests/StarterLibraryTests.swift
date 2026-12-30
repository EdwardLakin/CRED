import XCTest
@testable import InspectionCore

final class StarterLibraryTests: XCTestCase {
    func testOptionalChecklistsAndDesigns() throws {
        XCTAssertEqual(Checklist.starters.count, 7)
        for sample in Checklist.starters {
            XCTAssertTrue(sample.valid)
            XCTAssertFalse(sample.requirePhotos)
            let job = try XCTUnwrap(InspectionSetup(checklist: sample, asset: "Demo").makeInspection())
            XCTAssertEqual(job.checklist, sample)
        }
        for (_, preset) in ReportDesign.presets {
            XCTAssertEqual(try JSONDecoder().decode(ReportDesign.self, from: JSONEncoder().encode(preset)), preset)
        }
    }
    func testSignedCopiesAppearOnlyInArchiveOrAll() {
        let signed = SessionChoice(id: UUID(), title: "Unit", signed: true)
        let draft = SessionChoice(id: UUID(), title: "Other")
        let choices = [signed, draft]
        XCTAssertEqual(InspectionFilter.drafts.webRows(drafts: choices, approved: [], saved: [], query: "").map(\.id), [draft.id])
        XCTAssertEqual(InspectionFilter.approved.webRows(drafts: choices, approved: [], saved: [], query: "unit").map(\.id), [signed.id])
    }
}
