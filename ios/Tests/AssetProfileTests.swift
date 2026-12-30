import XCTest
@testable import InspectionCore

final class AssetProfileTests: XCTestCase {
    func testSearchIncludesSpokenAddressAndEditedIdentifier() throws {
        var job = Inspection(asset: "House inspection", customer: "", inspector: "")
        job.profile = try XCTUnwrap(AssetProfile.launch("Start a house inspection on 23 Heirloom Lane SE"))
        func matches(_ query: String) -> Bool {
            !InspectionFilter.all.results(in: [job], query: query).isEmpty
        }
        XCTAssertTrue(matches("heirloom"))
        job.profile?.fields["Address"] = "42 Main Street"
        XCTAssertFalse(matches("heirloom"))
        XCTAssertTrue(matches("42 main"))
        job.profile = AssetProfile(kind: "vehicle", fields: ["Unit": "TX-123"])
        XCTAssertTrue(matches("tx-123"))
        XCTAssertFalse(matches("TX-999"))
    }

    func testHouseAddressInOneTurnAndAfterWake() throws {
        let command = "start new house inspection on 23 Heirloom Lane SE"
        for prefix in ["CRED, ", "Hey CRED, "] {
            let input = prefix + command
            XCTAssertNotNil(VoiceIntent.parse(input, prompted: false))
            let p = try XCTUnwrap(AssetProfile.launch(input))
            XCTAssertEqual(p.kind, "house")
            XCTAssertEqual(p.fields["Address"], "23 Heirloom Lane SE")
        }
        XCTAssertNil(VoiceIntent.parse(command, prompted: false))
        var setup = SpokenInspection()
        _ = setup.hear("CRED")
        guard case .create(let input) = setup.hear("House inspection on 23 Heirloom Ln. SE") else {
            return XCTFail("Asked again for a known address")
        }
        XCTAssertEqual(AssetProfile.launch(input)?.fields["Address"], "23 Heirloom Ln. SE")
    }

    func testInlineDetailsAndWakeBoundary() throws {
        let text = "Start a move-out inspection at 123 Main Street, unit 204, for John Smith"
        XCTAssertNil(VoiceIntent.parse(text, prompted: false))
        let p = try XCTUnwrap(AssetProfile.launch("CRED, " + text))
        XCTAssertTrue(p.property)
        XCTAssertEqual(p.fields["Address"], "123 Main Street")
        XCTAssertEqual(p.fields["Unit"], "204")
        XCTAssertEqual(p.fields["Customer"], "John Smith")
        XCTAssertTrue(try XCTUnwrap(AssetProfile.launch("CRED, start a new vehicle inspection")).vehicle)
        XCTAssertNil(AssetProfile.launch("Read my house inspection"))
    }

    func testLabelAndMeter() {
        let result = AssetProfile.extract(["1HGCM82633A004352", "GVWR: 8200 lb", "S/N: AX12", "184,326 km"], meter: true)
        XCTAssertEqual(result["VIN"], "1HGCM82633A004352")
        XCTAssertEqual(result["GVWR"], "8200 lb")
        XCTAssertEqual(result["Serial number"], "AX12")
        XCTAssertEqual(result["Mileage"], "184,326 km")
        XCTAssertNil(AssetProfile.vin("1HGCM82633A00I352"))
        XCTAssertNil(AssetProfile.extract(["123 km"], meter: false)["Mileage"])
    }

    func testAssetFilesAreIndependentOfFindingsAndRevisions() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = Archive(directory: root)
        var job = Inspection(asset: "Test", customer: "", inspector: "")
        XCTAssertNil(try JSONDecoder().decode(Inspection.self, from: JSONEncoder().encode(job)).profile)
        let photo = UUID(), label = UUID()
        job.profile = AssetProfile(kind: "forklift", cover: photo, labels: [label])
        XCTAssertEqual(job.coverID, photo)
        XCTAssertFalse(job.readyForApproval)
        try archive.write([job])
        for file in [photo, label] { try Data([1]).write(to: archive.photo(file)) }
        let revision = try archive.revision(of: job)
        XCTAssertEqual(revision.profile?.files.count, 2)
        var jobs = [job, revision]
        try archive.deleteInspection(job.id, from: &jobs)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archive.photo(label).path))
        for file in try XCTUnwrap(revision.profile).files { XCTAssertEqual(try Data(contentsOf: archive.photo(file)), Data([1])) }
    }
}
