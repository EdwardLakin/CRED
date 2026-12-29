import Foundation
import XCTest
@testable import InspectionCore

final class WorkspaceIndexTests: XCTestCase {
    func testTwoEmptyWebDraftsDownloadAndReopenIndependently() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = Archive(directory: directory)
        let drafts = ["03:37", "03:32"].map { SessionChoice(id: UUID(), title: $0) }
        var jobs = [Inspection]()
        for (index, draft) in drafts.enumerated() {
            let remote = WebSnapshot(id: draft.id, title: draft.title, customer: "", date: 1, items: [])
            let seed = Inspection(id: draft.id, asset: draft.title, customer: "", inspector: "")
            let saved = try seed.accepting(remote)
            XCTAssertFalse(saved.needsSync)
            try archive.applyVerified(saved, replacing: nil, jobs: &jobs)
            jobs = try archive.load()
            let remaining = InspectionFilter.all.webRows(drafts: drafts, approved: [],
                saved: Set(jobs.map(\.id)), query: "")
            XCTAssertEqual(remaining.map(\.id), drafts.dropFirst(index + 1).map(\.id))
        }
        XCTAssertEqual(jobs.map(\.id), drafts.map(\.id))
        XCTAssertTrue(jobs.allSatisfy { $0.findings.isEmpty })
        jobs[0].save(Finding(note: "First note"))
        XCTAssertTrue(jobs[0].needsSync)
        XCTAssertFalse(jobs[1].needsSync)
    }

    func testFirstConnectionAndFilters() {
        let a = SessionChoice(id: UUID(), title: "Roof")
        let b = SessionChoice(id: UUID(), title: "Shop")
        let c = SessionChoice(id: UUID(), title: "Rear door")
        func rows(_ filter: InspectionFilter, _ term: String = "", _ saved: Set<UUID> = []) -> [UUID] {
            filter.webRows(drafts: [a,b], approved: [c], saved: saved, query: term).map(\.id)
        }
        XCTAssertEqual(rows(.all), [a.id,b.id,c.id])
        XCTAssertEqual(rows(.approved), [c.id])
        XCTAssertEqual(rows(.drafts), [a.id,b.id])
        XCTAssertEqual(rows(.all, "  DOOR "), [c.id])
        XCTAssertEqual(rows(.all, "", [b.id]), [a.id,c.id])
    }

    func testLocalDraftKeepsOnlineApprovalVisible() {
        let report = SessionChoice(id: UUID(), title: "Roof")
        for filter in [InspectionFilter.all, .approved] {
            let rows = filter.webRows(drafts: [report], approved: [report],
                                      saved: [report.id], query: "")
            XCTAssertEqual(rows.map(\.id), [report.id])
            XCTAssertTrue(filter.webRows(drafts: [], approved: [report], saved: [report.id],
                                         savedApproved: [report.id], query: "").isEmpty)
        }
    }

    func testApprovalDuringRefresh() {
        let a = SessionChoice(id: UUID(), title: "Roof")
        XCTAssertTrue(InspectionFilter.drafts.webRows(drafts: [a], approved: [a], saved: [], query: "").isEmpty)
        XCTAssertEqual(InspectionFilter.all.webRows(drafts: [a], approved: [a,a], saved: [], query: "").count, 1)
    }
}

final class RefreshPolicyTests: XCTestCase {
    func testNetworkAndForegroundDebounce() {
        var policy = RefreshPolicy()
        XCTAssertFalse(policy.networkChanged(available: true))
        XCTAssertFalse(policy.networkChanged(available: true))
        XCTAssertFalse(policy.networkChanged(available: false))
        XCTAssertTrue(policy.networkChanged(available: true))
        XCTAssertEqual(policy.wait(at: 10), 0)
        policy.finished(at: 10)
        XCTAssertEqual(policy.wait(at: 30), 280)
        XCTAssertEqual(policy.wait(at: 310), 0)
        policy.invalidate()
        XCTAssertEqual(policy.wait(at: 30), 0)
    }
}
