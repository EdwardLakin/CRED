import XCTest
@testable import InspectionCore

final class SpeechOptionsTests: XCTestCase {
    private func say(_ text: String) -> String {
        VoiceASpokenText.spoken(text, options: SpeechOptions())
    }

    func testIdentifiersAndBoundaries() {
        XCTAssertEqual(say("ID, I D, I.D. PDF VIN HVAC PSI"), "eye dee, eye dee, eye dee. pee dee eff vin aitch vack pee ess eye")
        XCTAssertEqual(say("Unit ID 005, valid inside."), "Unit eye dee zero zero five, valid inside.")
        XCTAssertEqual(say("VIN 1AB23"), "vin one AB two three")
        XCTAssertEqual(say("Dr Smith"), "Dr Smith")
    }

    func testMeasurementsAndAddresses() {
        let address = say("Starting at 23 Heirloom Ln. SE")
        XCTAssertTrue(address.contains("Heirloom Lane Southeast"), address)
        XCTAssertTrue(address.contains("twenty"), address)
        XCTAssertTrue(say("120 km").contains("kilometres"))
        XCTAssertEqual(say("1 km"), "one kilometre")
        XCTAssertEqual(say("2.05 mm"), "two point zero five millimetres")
        XCTAssertEqual(say("2024 Ford F-150").replacingOccurrences(of: "-", with: " "), "twenty twenty four Ford eff one fifty")
    }

    func testOverridesAndPersistence() throws {
        var preferences = Preferences()
        var options = SpeechOptions()
        options.speed = 1.1
        options.concise = true
        options.pronunciations = ["ID": "identifier", "A+B": "A plus B", "Lane SE": "lane south east"]
        XCTAssertEqual(VoiceASpokenText.spoken("ID A+B Lane SE", options: options), "identifier A plus B lane south east")
        preferences.speechOptions = options
        let stored = try JSONEncoder().encode(preferences)
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: stored).speechOptions, options)
        XCTAssertEqual(options.rate, 1.1)
        XCTAssertEqual(SpeechOptions().rate, 0.95)
    }

    func testCadenceAndStyle() {
        var options = SpeechOptions()
        let phrase = "Photo added. Another photo, add note, or save item?"
        XCTAssertEqual(VoiceASpokenText.phrases(phrase, options: options).map(\.pauseMS), [490, 0])
        XCTAssertEqual(VoiceASpokenText.phrases("Okay, saved. All set.", options: options).map(\.pauseMS), [190,380,0])
        options.concise = true
        XCTAssertEqual(options.phrasing(phrase), "Photo added. Anything else?")
        XCTAssertEqual(options.phrasing("Unable to save."), "Unable to save.")
    }
}
