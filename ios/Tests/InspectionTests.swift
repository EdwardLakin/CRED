import XCTest
@testable import InspectionCore

final class InspectionTests: XCTestCase {
    func testCommands() {
        for level in Severity.allCases {
            var item = Finding(note: "Forks")
            item.dictate("Severity \(level.rawValue), wear at heel")
            XCTAssertEqual(item.severity, level)
            XCTAssertEqual(item.note, "Forks\nwear at heel")
        }
    }
    func testNeverInfer() {
        for phrase in ["high pressure", "severity higher", "not critical", "share report", ""] {
            var item = Finding()
            item.dictate(phrase)
            XCTAssertNil(item.severity)
            XCTAssertEqual(item.note, phrase)
        }
    }
    func testReviewInvalidation() {
        var job = Inspection(asset: "305", customer: "", inspector: "")
        job.approve()
        XCTAssertFalse(job.reviewed)
        var detail = Finding(photoIDs: [UUID()])
        job.save(detail)
        job.approve()
        XCTAssertTrue(job.reviewed)
        detail.note = "edited"
        job.save(detail)
        XCTAssertEqual(job.findings.count, 1)
        XCTAssertFalse(job.reviewed)
    }
    func testOfflineRoundTrip() throws {
        let archive = Archive(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: archive.directory) }
        XCTAssertTrue(try archive.load().isEmpty)
        var job = Inspection(asset: "305", customer: "Demo", inspector: "A")
        job.save(Finding(note: "Leak", severity: .high, photoIDs: [UUID()]))
        try archive.write([job])
        XCTAssertEqual(try archive.load(), [job])
        try Data("broken".utf8).write(to: archive.index)
        XCTAssertThrowsError(try archive.load())
    }
}
