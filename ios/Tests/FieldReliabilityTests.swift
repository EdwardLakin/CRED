import XCTest
@testable import InspectionCore

final class FieldReliabilityTests: XCTestCase {
    private let archive = Archive(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    override func tearDown() { try? FileManager.default.removeItem(at: archive.directory) }

    func testCrashDuringImportAndAfterCommit() throws {
        var job = Inspection(asset: "305", customer: "Demo", inspector: "Alex")
        try archive.write([job])
        var draft = Finding(note: "Grouped evidence")
        for index in 1...52 {
            let id = UUID()
            try Data([UInt8(index)]).write(to: archive.photo(id))
            draft.photoIDs.append(id)
            try archive.checkpoint(Recovery(inspectionID: job.id, item: draft, pendingSpeech: ""))
            XCTAssertEqual(try archive.pendingDraft(for: job)?.item, draft)
        }
        job.save(draft)
        try archive.write([job])
        let loaded = try XCTUnwrap(archive.load().first)
        XCTAssertNil(try archive.pendingDraft(for: loaded))
        try archive.checkFiles(loaded)
        try archive.checkpoint(Recovery(inspectionID: job.id, item: draft, pendingSpeech: "Add note"))
        XCTAssertEqual(try archive.pendingDraft(for: loaded)?.pendingSpeech, "Add note")
        try FileManager.default.removeItem(at: archive.photo(draft.photoIDs[8]))
        XCTAssertThrowsError(try archive.checkFiles(loaded))
    }

    func testLostAcknowledgementDoesNotAuthorizeAnotherDevicesSignature() throws {
        var job = Inspection(asset: "305", customer: "Demo", inspector: "Alex")
        job.save(Finding(note: "First"))
        try archive.write([job])
        try archive.remember(job)
        let receipt = SignedReceipt(id: UUID(), revision: "new", signer: "Pat", signedAt: 123,
                                    pdfHash: "p", inkHash: "i", pdfSize: 20, inkSize: 10)
        let remote = WebSnapshot(id: job.id, title: job.asset, customer: job.customer, date: 1,
                                 items: job.webItems, revision: "new", approval: receipt)
        job.save(Finding(note: "Edited offline"))
        let prepared = try archive.recoverAcknowledgements(for: job, remote: remote)
        XCTAssertNil(prepared.web?.approval)
        XCTAssertThrowsError(try prepared.syncPlan(against: remote))
    }
}

extension FieldReliabilityTests {
    func testVoiceRouteAndCallRecovery() {
        var state = VoiceInterruption()
        state.begin(listening: false)
        XCTAssertFalse(state.end(allowed: true))
        state.begin(listening: true)
        state.begin(listening: false)
        XCTAssertTrue(state.end(allowed: true))
        XCTAssertFalse(state.end(allowed: true))
        state.begin(listening: true)
        state.cancel()
        XCTAssertFalse(state.end(allowed: true))
        state.begin(listening: true)
        XCTAssertFalse(state.end(allowed: false))
        XCTAssertFalse(state.end(allowed: true))
    }

    func testGroupedPhotoVoiceAndSignoffBoundaries() {
        XCTAssertEqual(VoiceIntent.parse("Hey CRED, add another photo to this item.", prompted: false), .photo)
        XCTAssertEqual(VoiceIntent.parse("Hey Inspector, add another picture", prompted: false, wake: .inspector), .photo)
        XCTAssertNil(VoiceIntent.parse("Hey credit, save item", prompted: false))
        XCTAssertNil(VoiceIntent.parse("Add another photo", prompted: false))
        for command in ["sign", "approve", "send report", "export PDF", "approve and export"] {
            XCTAssertEqual(VoiceIntent.parse("CRED, " + command, prompted: false), .unknown)
        }
    }
}

extension FieldReliabilityTests {
    func testReportLimitsAndPageBreaks() {
        let ids = (0..<53).map { _ in UUID() }
        for n in 1...53 {
            let finding = Finding(note: "Detail", photoIDs: Array(ids.prefix(n)))
            XCTAssertEqual(finding.reportRows.flatMap(\.ids), finding.photoIDs)
            XCTAssertEqual(ReportLayout.layout(for: finding, titleHeight: 22, noteHeight: 2000), .flowing)
            for row in finding.reportRows { XCTAssertLessThanOrEqual(row.ids.count, 2) }
        }
        XCTAssertEqual(ReportLayout.pixelLimit(width: 185, height: 132, form: false), 900)
        XCTAssertEqual(ReportLayout.pixelLimit(width: 540, height: 490, form: true), 2400)
        for nameHeight: CGFloat in [17, 34, 37, 70, 110] {
            let required = ReportLayout.approvalHeight(nameHeight: nameHeight)
            XCTAssertGreaterThanOrEqual(required, 74)
            XCTAssertGreaterThanOrEqual(required, nameHeight + 60)
        }
    }
}
