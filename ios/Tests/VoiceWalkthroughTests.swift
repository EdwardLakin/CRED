import XCTest
@testable import InspectionCore

final class VoiceWalkthroughTests: XCTestCase {
    private func hear(_ text: String) -> VoiceIntent? {
        VoiceIntent.parse(text, prompted: true, wake: AssistantWake("Riley"))
    }

    func testHouseWalkthrough() throws {
        let wake = AssistantWake("Riley")
        let start = "Hey Riley, start a new house inspection at 23 Heirloom Lane SE."
        XCTAssertNotNil(VoiceIntent.parse(start, prompted: false, wake: wake))
        let profile = try XCTUnwrap(AssetProfile.launch(start, wake: wake))
        XCTAssertEqual(profile.fields["Address"], "23 Heirloom Lane SE")
        XCTAssertTrue(VoiceWalkthrough.wantsCover("Yes, let’s add a cover photo."))
        var job = Inspection(asset: "House inspection", customer: "", inspector: "")
        job.profile = profile
        var journal = VoiceJournal(inspectionID: job.id)
        guard case let .located(area, note)? = hear("We’re in the kitchen. There’s damage to the lower cabinet beside the dishwasher.") else {
            return XCTFail("Expected a room and observation")
        }
        XCTAssertEqual(area, "the kitchen")
        XCTAssertTrue(note.contains("lower cabinet"))
        journal.pending = VoiceWalkthrough.finding(in: job, area: area, words: note)
        XCTAssertEqual(hear("Take a picture."), .photo)
        let photo = UUID()
        journal.pending?.photoIDs.append(photo)
        guard case let .append(extra)? = hear("Add a note that the cabinet needs replacement.") else {
            return XCTFail("Expected an appended note")
        }
        XCTAssertEqual(extra, "the cabinet needs replacement")
        journal.pending?.dictate(extra)
        XCTAssertEqual(hear("Save that."), .confirm)
        try journal.confirm(in: job)
        let saved = try journal.projected(job)
        XCTAssertEqual(saved.findings.count, 1)
        XCTAssertEqual(saved.findings.first?.photoIDs, [photo])
        guard case let .area(next)? = hear("Let’s move to the basement.") else { return XCTFail() }
        XCTAssertEqual(next, "the basement")
        guard case let .new(crack)? = hear("There’s a crack in the foundation approximately three feet long.") else { return XCTFail() }
        journal.pending = VoiceWalkthrough.finding(in: saved, area: next, words: crack)
        XCTAssertEqual(hear("Read back the findings."), .readAll)
        let read = VoiceWalkthrough.readback(saved.findings, pending: journal.pending).joined(separator: " ")
        for word in ["kitchen", "dishwasher", "replacement", "One photo", "Unsaved draft", "basement", "three feet long"] {
            XCTAssertTrue(read.contains(word), read)
        }
        XCTAssertEqual(hear("Finish the inspection."), .finishCapture)
        XCTAssertNotNil(journal.pending)
        XCTAssertEqual(hear("Save and review."), .saveAndReview)
        try journal.confirm(in: job)
        let reviewed = try journal.projected(job)
        XCTAssertEqual(reviewed.findings.count, 2)
        XCTAssertFalse(reviewed.isApproved)
    }

    func testBoundariesAndUnpunctuatedSpeech() {
        XCTAssertEqual(hear("We're in the kitchen there's damage"), .located("the kitchen", "there's damage"))
        XCTAssertEqual(hear("We are in the kitchen"), .area("the kitchen"))
        XCTAssertEqual(hear("Add a note that the light is off"), .append("the light is off"))
        XCTAssertFalse(VoiceWalkthrough.wantsCover("No, don't add a cover photo"))
        XCTAssertFalse(VoiceWalkthrough.wantsCover("Yes, skip the cover photo"))
        for text in ["Finish the inspection", "Save and review", "There is a crack", "Read back the findings"] {
            XCTAssertNil(VoiceIntent.parse(text, prompted: false))
        }
        XCTAssertNotEqual(hear("Don't finish the inspection"), .finishCapture)
        XCTAssertNotEqual(hear("Do not save and review"), .saveAndReview)
        XCTAssertEqual(hear("Read back the last finding"), .readLast)
    }

    func testLongReadback() {
        var item = Finding()
        item.note = String(repeating: "broken tile ", count: 45) + "end of note"
        let parts = VoiceWalkthrough.readback([item], pending: nil)
        XCTAssertTrue(parts.allSatisfy { $0.count <= 100 })
        XCTAssertTrue(parts.joined(separator: " ").hasSuffix("end of note"))
        XCTAssertTrue(VoiceWalkthrough.readback([], pending: nil).isEmpty)
    }
}
