import XCTest
@testable import InspectionCore

final class PresentationTests: XCTestCase {
    func testEmptyDraftHidesOnlyEvidenceSyncedOnDashboard() {
        var job = Inspection(asset: "New Session", customer: "", inspector: "")
        XCTAssertFalse(SaveState.synced.isVisibleOnDashboard(for: job))
        XCTAssertTrue(SaveState.pending.isVisibleOnDashboard(for: job))
        XCTAssertTrue(SaveState.attention.isVisibleOnDashboard(for: job))
        job.save(Finding(note: "Check flooring"))
        XCTAssertTrue(SaveState.synced.isVisibleOnDashboard(for: job))
    }

    func testFourStepsAndLabels() {
        XCTAssertEqual(ReportStage.allCases.map(\.rawValue), ["Capture", "Review", "Approve", "Export"])
        XCTAssertEqual(ReportStage.allCases.map(\.position), [0,1,2,3])
        var job = Inspection(asset: "Rental inspection", customer: "", inspector: "")
        XCTAssertEqual(job.reviewLabel, "Review 0 items")
        job.save(Finding(photoIDs: [UUID(), UUID(), UUID()], name: "Bathroom flooring"))
        XCTAssertEqual(job.reviewLabel, "Review 1 item")
        job.save(Finding(photoIDs: [UUID(), UUID()], name: "Kitchen ceiling"))
        job.save(Finding(photoIDs: [UUID()], name: "Fireplace"))
        XCTAssertEqual(job.reviewLabel, "Review 3 items")
        XCTAssertEqual(job.findings.map(\.countLabel), ["3 photos", "2 photos", "1 photo"])
        XCTAssertEqual(job.findings.map(\.displayTitle), ["Bathroom flooring","Kitchen ceiling","Fireplace"])
    }

    func testEditReopenAndRestore() throws {
        var job = Inspection(asset: "Demo", customer: "", inspector: "")
        var item = Finding(note: "Lifting at baseboard", severity: .medium,
                           photoIDs: [UUID(),UUID(),UUID()], name: "Bathroom flooring")
        let key = item.photoIDs[1]
        let copy = UUID()
        item.mark(key, copy: copy)
        job.save(item)
        job.approve()
        var reopened = try JSONDecoder().decode(Inspection.self, from: JSONEncoder().encode(job))
        var changed = reopened.findings[0]
        XCTAssertEqual(changed.displayed(key), copy)
        changed.mark(key, copy: nil)
        changed.removePhoto(key)
        reopened.save(changed)
        XCTAssertFalse(reopened.reviewed)
        XCTAssertEqual(reopened.reviewLabel, "Review 1 item")
        XCTAssertEqual(reopened.findings[0].countLabel, "2 photos")
        XCTAssertEqual(reopened.findings[0].displayTitle, item.name)
        XCTAssertEqual(reopened.findings[0].severity, .medium)
        XCTAssertEqual(reopened.findings[0].note, item.note)
    }

    func testFormsHaveSeparateFullPageRows() {
        let ids = [UUID(),UUID()]
        let form = Finding(photoIDs: ids, isForm: true)
        XCTAssertEqual(form.countLabel, "2 pages")
        XCTAssertEqual(form.reportRows.map(\.ids), [[ids[0]], [ids[1]]])
        XCTAssertEqual(Finding(photoIDs: ids).reportRows.map(\.ids), [ids])
        XCTAssertEqual(Finding(note: "Damage\nSecond line").displayTitle, "Damage")
        XCTAssertEqual(Finding(note: "Only a note").countLabel, "Note")
        XCTAssertEqual(Finding(step: .plate).displayTitle, "Capacity Plate")
    }
}

extension PresentationTests {
    func testReportPresentationPreservesNotesAndSyncTitle() {
        var job = Inspection(asset: "House inspection on 123 Park Road inspection", customer: "", inspector: "Inspector")
        job.profile = AssetProfile(kind: "house", fields: ["Address": "123 Park Road", "Purpose": "Warranty inspection"])
        XCTAssertTrue(job.exportFilename.hasPrefix("123 Park Road"))
        XCTAssertEqual(job.reportPurpose, "Warranty inspection")
        XCTAssertTrue(job.asset.hasPrefix("House inspection on"))
        let note = "Area: Entry\nLoose trim\nSuggested next step: Ask the builder to inspect."
        let item = Finding(note: note)
        XCTAssertEqual(item.reportHeading(1), "Loose trim")
        XCTAssertEqual(item.reportArea, "Entry")
        XCTAssertEqual(item.reportSections.observation, "Area: Entry\nLoose trim")
        XCTAssertEqual(item.reportSections.action, "Ask the builder to inspect.")
        XCTAssertEqual(item.note, note)
        XCTAssertTrue(Finding(note: "Loose trim").reportSections.action.isEmpty)
    }
}
