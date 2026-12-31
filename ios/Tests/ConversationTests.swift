import XCTest
@testable import InspectionCore

final class ConversationTests: XCTestCase {
    private let bailey = AssistantWake("Bailey")

    private func hear(_ text: String, _ conversation: inout CaptureConversation, prompted: Bool = false) -> VoiceIntent? {
        guard let intent = VoiceIntent.parse(text, prompted: prompted, wake: bailey) else { return nil }
        return conversation.capture(intent, input: text, wake: bailey)
    }

    func testOneBreathFinding() {
        var session = CaptureConversation()
        XCTAssertEqual(hear("Bailey, basement wall is cracked.", &session), .new("basement wall is cracked"))
        XCTAssertEqual(hear("Hey Bailey add an item, sink is dripping", &session), .new("sink is dripping"))
        XCTAssertEqual(hear("Bailey add item: Door sticks", &session), .new("Door sticks"))
        XCTAssertEqual(hear("Bailey, loose handrail", &session), .new("loose handrail"))
        XCTAssertNil(hear("loose handrail", &session))
        XCTAssertEqual(hear("Bailey new item front door", &session), .named("front door"))
        XCTAssertEqual(hear("Bailey add a note broken hinge", &session), .append("broken hinge"))
    }

    func testDescriptionPromptOnlyAcceptsOneTurn() {
        var session = CaptureConversation()
        XCTAssertEqual(hear("Bailey, add an item", &session), .wake)
        XCTAssertEqual(hear("Garage door sticks", &session, prompted: true), .new("Garage door sticks"))
        XCTAssertEqual(hear("Garage door sticks", &session, prompted: true), .unknown)
        XCTAssertEqual(hear("Bailey add a finding", &session), .wake)
        XCTAssertEqual(hear("Take a picture", &session, prompted: true), .photo)
        XCTAssertEqual(hear("Garage door sticks", &session, prompted: true), .unknown)
        XCTAssertEqual(hear("Bailey add item", &session), .wake)
        XCTAssertEqual(hear("Is the wall cracked", &session, prompted: true), .unknown)
        XCTAssertEqual(hear("Bailey did I save the loose handrail?", &session), .unknown)
        XCTAssertEqual(hear("Bailey add items", &session), .unknown)
        XCTAssertEqual(hear("Bailey save item", &session), .confirm)
    }

    func testPendingDraftAndHypotheticalQuestions() {
        var session = CaptureConversation()
        let input = "Bailey, the hinge is broken"
        XCTAssertEqual(session.capture(.unknown, input: input, wake: bailey, hasDraft: true),
                       .append("the hinge is broken"))
        XCTAssertEqual(hear("Bailey if the wall is cracked should I call an engineer", &session), .unknown)
        XCTAssertEqual(hear("Bailey add an item", &session), .wake)
        XCTAssertEqual(hear("Suppose the wall is cracked", &session, prompted: true), .unknown)
    }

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

    func testPersonalizedWakeAndFollowUp() throws {
        let wake = AssistantWake("  Riley   Jo ", seconds: 15)
        XCTAssertEqual(wake.name, "Riley Jo")
        for name in ["Riley Jo", "hey riley jo", "Hey, RILEY  Jo"] {
            XCTAssertEqual(VoiceIntent.parse(name, prompted: false, wake: wake), .wake)
            XCTAssertEqual(VoiceIntent.parse(name + ", take a photo", prompted: false, wake: wake), .photo)
            XCTAssertTrue(CaptureConversation.ends(name + ", go to sleep", wake: wake))
            let request = name + ", start new house inspection on 23 Heirloom Lane SE"
            XCTAssertEqual(AssetProfile.launch(request, wake: wake)?.fields["Address"], "23 Heirloom Lane SE")
            var setup = SpokenInspection()
            XCTAssertEqual(setup.hear(name + ", start a house inspection", wake: wake),
                           .ask("What's the address or property ID?"))
        }
        for text in ["CRED", "Riley", "Riley Jones", "Riley Jo’s", "I said Riley Jo", "take a photo"] {
            XCTAssertNil(VoiceIntent.parse(text, prompted: false, wake: wake))
        }
        XCTAssertEqual(VoiceIntent.parse("take a photo", prompted: true, wake: wake), .photo)
        XCTAssertEqual(VoiceIntent.parse("Hey O’Neil, save item", prompted: false, wake: AssistantWake("O'Neil")), .confirm)
    }

    func testWakeTrialOnlyScoresThreeAttempts() {
        var trial = WakeTrial(wake: AssistantWake("Casey"))
        trial.score("Hey Casey")
        trial.score("Casey's")
        trial.score("Casey, save item")
        trial.score("Casey")
        XCTAssertEqual(trial.matches, 2)
        XCTAssertEqual(trial.attempts, 3)
    }

    func testLegacyPreferencesAndWindowChoices() throws {
        var prefs = Preferences()
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let legacy = try decoder.decode(Preferences.self, from: encoder.encode(prefs))
        XCTAssertEqual(legacy.voiceSettings.name, "CRED")
        XCTAssertEqual(legacy.voiceSettings.seconds, 5)
        for invalid in ["", "  ", "Hey", "new item", "1234", "Riley!", "One Two Three Four"] {
            XCTAssertFalse(AssistantWake.valid(invalid))
            XCTAssertEqual(AssistantWake(invalid, seconds: 999), AssistantWake())
        }
        for seconds in [5, 10, 15, 30] {
            prefs.assistantName = "Jamie"
            prefs.conversationSeconds = seconds
            let saved = try decoder.decode(Preferences.self, from: encoder.encode(prefs))
            XCTAssertEqual(saved.voiceSettings.name, "Jamie")
            XCTAssertEqual(saved.voiceSettings.seconds, seconds)
        }
    }

    func testLimitedHistory() {
        var chat = CaptureConversation()
        for i in 0..<9 { chat.remember("turn \(i)", "reply") }
        XCTAssertEqual(chat.turns.count, 4)
        XCTAssertFalse(chat.turns.joined().contains("turn 0"))
    }
}
