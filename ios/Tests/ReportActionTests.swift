import XCTest
@testable import InspectionCore

final class ReportActionTests: XCTestCase {
    func testEditAndDeletePreserveSignedOriginal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = Archive(directory: root)
        try archive.write([])
        let photo = UUID(), mark = UUID()
        try Data([1]).write(to: archive.photo(photo))
        try Data([2]).write(to: archive.photo(mark))
        var job = Inspection(asset: "Rental", customer: "A", inspector: "B")
        job.save(Finding(note: "Door", photoIDs: [photo], markedCopies: [photo:mark]))
        let signed = try XCTUnwrap(job.approvedCopy(inspector: "B", ink: Data([3]), confirmed: true))
        var draft = try archive.revision(of: signed)
        XCTAssertNotEqual(draft.id, signed.id)
        XCTAssertEqual(draft.revisionOf, signed.id)
        XCTAssertNil(draft.signature)
        XCTAssertNil(draft.web)
        XCTAssertFalse(draft.reviewed)
        XCTAssertFalse(draft.needsSync)
        var item = draft.findings[0]
        XCTAssertNotEqual(item.id, job.findings[0].id)
        let copied = item.photoIDs[0]
        XCTAssertNotEqual(copied, photo)
        XCTAssertEqual(try Data(contentsOf: archive.photo(item.displayed(copied))), Data([2]))
        item.note = "Updated"
        item.photoIDs.append(UUID())
        draft.save(item)
        XCTAssertEqual(draft.findings[0].photoIDs.count, 2)
        XCTAssertTrue(try XCTUnwrap(draft.approvedCopy(inspector: "B", ink: Data([4]), confirmed: true)).needsSync)
        var jobs = [signed]
        try archive.insert(draft, into: &jobs)
        try archive.deleteInspection(draft.id, from: &jobs)
        XCTAssertEqual(try archive.load(), [signed])
        try archive.checkFiles(signed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archive.photo(copied).path))
    }

    func testOfflineIndexRefreshAndEvictionAreScoped() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let org = UUID()
        let archive = AccountScope(organizationID: org, userID: UUID()).archive(under: root)
        let other = AccountScope(organizationID: org, userID: UUID()).archive(under: root)
        var row = SessionChoice(id: UUID(), title: "Rental", version: "1")
        try archive.cache(Data([1]), for: row)
        XCTAssertTrue(other.savedReports().isEmpty)
        XCTAssertEqual(Archive(directory: archive.directory).savedReports().first?.id, row.id)
        row.version = "2"
        try archive.cache(Data([2]), for: row)
        XCTAssertEqual(archive.savedReports().map(\.version), ["2"])
        XCTAssertEqual(try Data(contentsOf: archive.cachedPDF(row.id)), Data([2]))
        archive.evict(row.id)
        XCTAssertTrue(archive.savedReports().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archive.cachedPDF(row.id).path))
    }
}
