import XCTest
@testable import InspectionCore

final class CloudAssetsTests: XCTestCase {
    func testFirstWritePullAndReplay() throws {
        var source = Inspection(asset: "Rental", customer: "", inspector: "Inspector")
        source.profile = AssetProfile(kind: "property", fields: ["Unit": "102"], cover: UUID(), labels: [UUID()])
        XCTAssertTrue(source.assetPending)
        XCTAssertTrue(try source.assetDirection(version: nil, details: nil) == .send)
        let device = Inspection(id: source.id, asset: source.asset, customer: "", inspector: "")
        let version = UUID()
        let details = CloudDetails(source)
        XCTAssertTrue(try device.assetDirection(version: version, details: details) == .receive)
        XCTAssertTrue(try source.assetDirection(version: version, details: details) == .keep)
        source.assetBaseline = AssetBaseline(version: version, details: details)
        XCTAssertFalse(source.assetPending)
        source.profile?.queuedVIN = "local consent"
        XCTAssertFalse(source.assetPending)
        XCTAssertNil(CloudDetails(source).profile?.queuedVIN)
        source.profile?.labels = []
        XCTAssertTrue(source.assetPending)
        XCTAssertTrue(try source.assetDirection(version: version, details: details) == .send)
        XCTAssertThrowsError(try source.assetDirection(version: UUID(), details: details))
    }

    func testPullChangesAndMissingRemote() throws {
        var item = Inspection(asset: "Vehicle", customer: "", inspector: "")
        item.profile = AssetProfile(kind: "truck")
        item.assetBaseline = AssetBaseline(version: UUID(), details: CloudDetails(item))
        var web = CloudDetails(item)
        web.profile?.fields["Unit"] = "302"
        XCTAssertTrue(try item.assetDirection(version: UUID(), details: web) == .receive)
        XCTAssertThrowsError(try item.assetDirection(version: nil, details: nil))
        let copy = try JSONDecoder().decode(Inspection.self, from: JSONEncoder().encode(item))
        XCTAssertEqual(item,copy)
    }
}
