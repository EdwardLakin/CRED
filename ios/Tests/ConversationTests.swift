import XCTest
@testable import InspectionCore

final class ConversationTests: XCTestCase {
    func testSilenceAndWakeBoundary() {
        XCTAssertNil(VoiceIntent.parse("", prompted: true))
        XCTAssertNil(VoiceIntent.parse(" ... ", prompted: true))
        XCTAssertEqual(VoiceIntent.parse("CRED", prompted: false), .wake)
        XCTAssertEqual(VoiceIntent.parse("What did I say?", prompted: true), .unknown)
        XCTAssertNil(VoiceIntent.parse("What did I say?", prompted: false))
        XCTAssertTrue(CaptureConversation.ends("CRED, that's all."))
        XCTAssertFalse(CaptureConversation.ends("That's all the damage I found"))
    }

    func testModelCannotCommitOrInventEvidence() {
        let input = "I see a cracked tile"
        XCTAssertEqual(CaptureConversation.resolve("finding", value: "cracked tile", input: input), .new("cracked tile"))
        XCTAssertNil(CaptureConversation.resolve("note", value: "leak", input: input))
        XCTAssertNil(CaptureConversation.resolve("severity", value: "high", input: input))
        for action in ["confirm", "save", "cancel", "photo"] {
            XCTAssertNil(CaptureConversation.resolve(action, value: input, input: input))
        }
    }

    func testLimitedHistory() {
        var chat = CaptureConversation()
        for i in 0..<9 { chat.remember("turn \(i)", "reply") }
        XCTAssertEqual(chat.turns.count, 4)
        XCTAssertFalse(chat.turns.joined().contains("turn 0"))
    }
}
