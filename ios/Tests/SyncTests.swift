import XCTest
@testable import InspectionCore

final class SyncTests: XCTestCase {
    func fixture() -> Inspection {
        var job = Inspection(asset: "305", customer: "Demo", inspector: "Alex")
        job.save(Finding(note: "Inspect", severity: .high, photoIDs: [UUID(),UUID()], name: "Forks"))
        return job
    }
    func snapshot(_ job: Inspection) -> WebSnapshot {
        var rows = job.webItems
        for i in rows.indices { rows[i].version = "revision-1" }
        return WebSnapshot(id: job.id, title: job.asset, customer: job.customer, date: 1, items: rows)
    }
    func testInterrupted50PhotoSyncAndLostResponse() throws {
        var job = fixture()
        for index in 1...24 { job.save(Finding(note: "Check \(index)", photoIDs: [UUID(),UUID()])) }
        var remote = snapshot(job)
        remote.items.removeLast(24)
        let restored = try JSONDecoder().decode(Inspection.self, from: JSONEncoder().encode(job))
        let changes = try restored.syncPlan(against: remote)
        XCTAssertEqual(changes.flatMap(\.newPhotos).count, 48)
        XCTAssertThrowsError(try restored.accepting(remote))
        let ack = snapshot(job)
        XCTAssertTrue(try restored.syncPlan(against: ack).isEmpty)
        let synced = try restored.accepting(ack)
        XCTAssertFalse(synced.needsSync)
        XCTAssertTrue(try synced.syncPlan(against: ack).isEmpty)
        XCTAssertEqual(synced.findings, job.findings)
    }

    func testConcurrentChangesNeverOverwrite() throws {
        let job = fixture()
        var remote = snapshot(job)
        var local = try job.accepting(remote)
        local.findings[0].note = "Phone"
        remote.items[0].note = "Web"
        XCTAssertThrowsError(try local.accepting(remote))
        XCTAssertEqual(local.findings[0].note, "Phone")
        remote.items.removeAll()
        XCTAssertThrowsError(try local.syncPlan(against: remote))
        XCTAssertThrowsError(try local.syncPlan(against: snapshot(fixture())))
    }

    func testOfflineAppendAndNoteChanges() throws {
        let job = fixture()
        let remote = snapshot(job)
        var local = try job.accepting(remote)
        let photo = UUID()
        local.findings[0].note = "Updated"
        local.findings[0].photoIDs.append(photo)
        let changes = try local.syncPlan(against: remote)
        XCTAssertEqual(changes.first?.version, "revision-1")
        XCTAssertEqual(changes.first?.newPhotos, [photo])
        XCTAssertEqual(changes.first?.item.note, "Updated")
        local.findings[0].photoIDs.reverse()
        XCTAssertThrowsError(try local.syncPlan(against: remote))
    }

    func testIncomingChangesPreserveOriginalAndProtectApproval() throws {
        var job = fixture()
        let original = job.findings[0].photoIDs[0], marked = UUID()
        job.findings[0].mark(original, copy: marked)
        var remote = snapshot(job)
        XCTAssertEqual(remote.items[0].photos[0], marked)
        let local = try job.accepting(remote)
        remote.items[0].note = "Changed on web"
        remote.items[0].photos.append(UUID())
        let updated = try local.accepting(remote)
        XCTAssertEqual(updated.findings[0].photoIDs[0], original)
        XCTAssertEqual(updated.findings[0].displayed(original), marked)
        XCTAssertEqual(updated.findings[0].note, "Changed on web")
        let signed = try XCTUnwrap(local.approvedCopy(inspector:"Alex", ink:Data([1]), confirmed:true))
        XCTAssertThrowsError(try signed.accepting(remote))
    }

    func testDraftAndStaleResponseBlockAtomicCommit() throws {
        let archive = Archive(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: archive.directory) }
        var job = fixture()
        job.findings[0].photoIDs = []
        var jobs = [job]
        try archive.write(jobs)
        let next = try job.accepting(snapshot(job))
        try archive.checkpoint(Recovery(inspectionID:job.id, item:job.findings[0], pendingSpeech:"unsaved"))
        XCTAssertThrowsError(try archive.applyVerified(next, replacing:job, jobs:&jobs))
        try archive.clearDraft(job.id)
        jobs[0].findings[0].note = "Newer"
        XCTAssertThrowsError(try archive.applyVerified(next, replacing:job, jobs:&jobs))
        XCTAssertEqual(try archive.load(), [job])
        jobs = [job]
        try archive.applyVerified(next, replacing:job, jobs:&jobs)
        XCTAssertFalse(try archive.load()[0].needsSync)
    }

    func testOfflineEditAfterLostAcknowledgement() throws {
        let archive = Archive(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: archive.directory) }
        var job = fixture()
        try archive.write([job])
        try archive.remember(job)
        var remote = snapshot(job)
        job.findings[0].note = "Later offline edit"
        let retry = try archive.recoverAcknowledgements(for: job, remote: remote)
        XCTAssertEqual(try retry.syncPlan(against: remote).first?.item.note, "Later offline edit")
        remote.items[0].note = "Unrelated web edit"
        let conflict = try archive.recoverAcknowledgements(for: job, remote: remote)
        XCTAssertThrowsError(try conflict.syncPlan(against: remote))
    }
}
