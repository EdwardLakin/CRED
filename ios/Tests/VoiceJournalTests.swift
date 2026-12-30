import XCTest
@testable import InspectionCore

final class VoiceJournalTests: XCTestCase {
    private func fixture() -> (Archive, Inspection) {
        let store = Archive(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        return (store, Inspection(asset: "Rental", customer: "", inspector: "Test"))
    }

    func testConfirmedItemsPersistAndReplayWithoutDuplicates() throws {
        let (store, job) = fixture()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.write([job])
        var journal = VoiceJournal(inspectionID: job.id, pending: Finding(note: "Floor damaged"))
        try store.writeVoiceJournal(journal)
        XCTAssertEqual(try store.voiceJournal(job.id)?.pending, journal.pending)
        try journal.confirm(in: job)
        journal.pending = Finding(note: "Door sticking")
        try journal.confirm(in: job)
        try store.writeVoiceJournal(journal)
        XCTAssertTrue(try store.load()[0].findings.isEmpty)
        let projected = try journal.projected(job)
        XCTAssertEqual(projected.findings.map(\.note), ["Floor damaged", "Door sticking"])
        // Crash after the archive write but before journal cleanup.
        try store.write([projected])
        var reopened = try store.load()
        try store.flushVoiceJournal(job.id, jobs: &reopened)
        XCTAssertEqual(reopened, [projected])
        XCTAssertNil(try store.voiceJournal(job.id))
        XCTAssertNil(try store.voiceJournal(UUID()))
    }

    func testConfirmRepeatedEditAndConflict() throws {
        let (_, initial) = fixture()
        var job = initial
        job.save(Finding(note: "Original"))
        var draft = try XCTUnwrap(job.findings.first)
        draft.note = "First change"
        var journal = VoiceJournal(inspectionID: job.id, pending: draft)
        try journal.confirm(in: job)
        draft.note = "Second change"
        journal.pending = draft
        try journal.confirm(in: job)
        let projected = try journal.projected(job)
        XCTAssertEqual(projected.findings.count, 1)
        XCTAssertEqual(projected.findings.first?.note, "Second change")
        XCTAssertEqual(try journal.projected(projected), projected)
        var changed = job
        draft.note = "Manual edit"
        changed.save(draft)
        XCTAssertThrowsError(try journal.projected(changed))
        XCTAssertThrowsError(try journal.projected(initial))
    }

    func testPendingSurvivesFlushAndDeletedInspectionRemovesJournal() throws {
        let (store, job) = fixture()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        var jobs = [job]
        try store.write(jobs)
        var journal = VoiceJournal(inspectionID: job.id, pending: Finding(note: "Confirmed"))
        try journal.confirm(in: job)
        journal.pending = Finding(note: "Not confirmed")
        try store.writeVoiceJournal(journal)
        try store.flushVoiceJournal(job.id, jobs: &jobs)
        XCTAssertEqual(jobs[0].findings.count, 1)
        XCTAssertEqual(try store.voiceJournal(job.id)?.pending?.note, "Not confirmed")
        try store.deleteInspection(job.id, from: &jobs)
        XCTAssertNil(try store.voiceJournal(job.id))
    }

    func testWakeWordRequiredAndFixedVoiceDigits() {
        XCTAssertNil(VoiceIntent.parse("new item bathroom", prompted: false))
        XCTAssertEqual(VoiceIntent.parse("CRED, new item bathroom", prompted: false), .named("bathroom"))
        XCTAssertEqual(VoiceIntent.parse("CRED", prompted: false), .wake)
        XCTAssertEqual(VoiceASpokenText.expandDigits("305"), "three zero five")
    }
}
