import XCTest
@testable import InspectionCore

final class SpokenInspectionTests: XCTestCase {
    func testHouseReadbackAndSingleCreation() {
        var setup = SpokenInspection()
        XCTAssertEqual(setup.hear("Hey Vera, start a new house inspection."), .ask("What's the address or property ID?"))
        guard case .ask(let prompt) = setup.hear("123 Main Street") else { return XCTFail() }
        XCTAssertTrue(prompt.contains("123 Main Street"))
        XCTAssertEqual(setup.hear("Yes."), .create("House inspection — 123 Main Street"))
        guard case .finish = setup.hear("yes") else { return XCTFail() }
    }

    func testVehicleCorrection() {
        var setup = SpokenInspection()
        let question = SpokenInspection.Outcome.ask("What's the unit number, plate or VIN?")
        XCTAssertEqual(setup.hear("Vera, begin a vehicle inspection"), question)
        _ = setup.hear("Unit 12")
        XCTAssertEqual(setup.hear("No"), question)
        _ = setup.hear("Unit 21")
        XCTAssertEqual(setup.hear("confirm"), .create("Vehicle inspection — Unit 21"))
    }

    func testFreeformAndCancellation() {
        var setup = SpokenInspection()
        _ = setup.hear("Vera, start a new inspection")
        _ = setup.hear("solar array")
        _ = setup.hear("Roof B")
        XCTAssertEqual(setup.hear("yes"), .create("Solar array inspection — Roof B"))
        _ = setup.hear("Vera, start a forklift inspection")
        _ = setup.hear("FL-4")
        XCTAssertEqual(setup.hear("cancel"), .finish("Setup cancelled."))
        guard case .finish = setup.hear("yes") else { return XCTFail() }
        XCTAssertNil(SpokenInspection.requestedType("read the last inspection"))
        XCTAssertNil(VoiceIntent.parse("start a new house inspection", prompted: false))
    }
}
