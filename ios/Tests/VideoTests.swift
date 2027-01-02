import XCTest
@testable import InspectionCore

final class VideoTests: XCTestCase {
    func testBoundariesAndWake() {
        XCTAssertTrue(VideoClip.accepts(60))
        for d in [0, -1, 60.01, Double.infinity, Double.nan] { XCTAssertFalse(VideoClip.accepts(d)) }
        XCTAssertNil(VoiceIntent.parse("record a video", prompted: false))
        XCTAssertEqual(VoiceIntent.parse("Bailey, record a video", prompted: false, wake: AssistantWake("Bailey")), .video)
        XCTAssertEqual(VoiceIntent.parse("take photo", prompted: true), .photo)
    }

    func testOfflineAndIncremental() throws {
        var job = Inspection(asset: "Roof", customer: "", inspector: "Pat")
        var item = Finding()
        let old = try JSONDecoder().decode(Finding.self, from: JSONEncoder().encode(item))
        XCTAssertTrue(old.clips.isEmpty)
        item.clips = [VideoClip()]
        XCTAssertTrue(job.canShareReport)
        job.save(item)
        XCTAssertFalse(job.canShareReport)
        XCTAssertEqual(job.findings.count, 1)
        let restored = try JSONDecoder().decode(Inspection.self, from: JSONEncoder().encode(job))
        let remote = WebSnapshot(id: job.id, title: job.asset, customer: "", date: 0, items: restored.webItems)
        var confirmed = remote
        confirmed.items[0].version = "1"
        job = try restored.accepting(confirmed)
        XCTAssertFalse(job.evidencePending)
        XCTAssertFalse(job.canShareReport, "Synced clips still need a signed report")
        let extra = VideoClip()
        item.clips.append(extra)
        item.photoIDs.append(UUID())
        job.save(item)
        let delta = try XCTUnwrap(job.syncPlan(against: confirmed).first)
        XCTAssertEqual(delta.newVideos, [extra])
        XCTAssertEqual(delta.newPhotos, item.photoIDs)
        XCTAssertEqual(try restored.accepting(confirmed).findings.first?.clips, old.clips + [item.clips[0]])
    }
}
