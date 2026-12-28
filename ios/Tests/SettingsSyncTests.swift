import XCTest
@testable import InspectionCore

final class SettingsSyncTests: XCTestCase {
    private let template = Checklist(name: "Loader", sections: [ChecklistSection(name: "Cab", items: "Seat, Belt")], requirePhotos: true)
    private func snapshot(_ settings: Preferences) -> SettingsSnapshot {
        SettingsSnapshot(revision: "r", value: settings.shared)
    }

    func testFirstPullUsesStudioAndNeverSharesInk() throws {
        var web = Preferences(business: Business(name: "Demo", logo: Data([1])), inspector: "Alex")
        try web.saveTemplate(template)
        let phone = Preferences(signature: Data([4,5]))
        let data = try JSONEncoder().encode(snapshot(web))
        let result = try phone.applying(JSONDecoder().decode(SettingsSnapshot.self, from: data))
        XCTAssertEqual(result.shared, web.shared)
        XCTAssertEqual(result.signature, phone.signature)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(result.shared), as: UTF8.self).contains("signature"))
        XCTAssertEqual(result.templates.first?.sections.first?.titles, ["Cab Seat","Cab Belt"])
    }

    func testOfflineRestartAndLostWriteResponse() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let archive = Archive(directory: url)
        var phone = try Preferences().applying(snapshot(Preferences()))
        phone.wake = .inspector
        try phone.saveTemplate(template)
        try archive.writePreferences(phone)
        let restored = try archive.loadPreferences(defaultInspector: "")
        var web = Preferences()
        web.appearance = .dark
        web.business.name = "Studio"
        let merged = try restored.merging(snapshot(web))
        XCTAssertEqual(merged.templates,[template])
        XCTAssertEqual(merged.appearance,.dark)
        XCTAssertEqual(merged.business.name,"Studio")
        XCTAssertEqual(merged.wake,.inspector)
        XCTAssertEqual(try restored.merging(SettingsSnapshot(revision:"new",value:merged)),merged)
    }

    func testEditAgainstDeletionNeedsChoice() throws {
        var web = Preferences()
        try web.saveTemplate(template)
        var phone = try Preferences().applying(snapshot(web))
        phone.templates[0].requirePhotos = false
        phone.voice = false
        web.templates = []
        web.inspector = "Pat"
        XCTAssertThrowsError(try phone.merging(snapshot(web)))
        let kept = try phone.merging(snapshot(web), choice:.local)
        XCTAssertEqual(kept.inspector,"Pat")
        XCTAssertEqual(kept.templates,phone.templates)
        let removed = try phone.merging(snapshot(web), choice:.web)
        XCTAssertTrue(removed.templates.isEmpty)
        XCTAssertFalse(removed.voice)
    }

    func testIndependentTemplatesAndBrandConflict() throws {
        var phone = Preferences()
        try phone.saveTemplate(template)
        phone.business.name = "One"
        var web = Preferences()
        web.business.name = "Two"
        try web.saveTemplate(Checklist(name:"Truck", sections:template.sections))
        XCTAssertThrowsError(try phone.merging(snapshot(web)))
        let merged = try phone.merging(snapshot(web),choice:.web)
        XCTAssertEqual(merged.business.name,"Two")
        XCTAssertEqual(merged.templates.count,2)
        web.templates[0].name = "loader"
        XCTAssertThrowsError(try phone.merging(snapshot(web),choice:.web))
    }
}
