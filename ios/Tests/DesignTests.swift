import XCTest
@testable import InspectionCore

final class DesignTests: XCTestCase {
    func testPhotoLayoutRetainsOrderAndForms() {
        let ids = (0..<8).map { _ in UUID() }
        var item = Finding(photoIDs: ids)
        for layout in ReportDesign.Layout.allCases {
            for count in 1...3 {
                let design = ReportDesign(layout: layout, columns: count)
                let rows = design.rows(item)
                XCTAssertEqual(rows.flatMap(\.ids), ids)
                XCTAssertTrue(rows.allSatisfy { $0.ids.count <= count })
                if layout == .featured { XCTAssertEqual(rows.first?.ids, [ids[0]]) }
                if layout == .stacked { XCTAssertEqual(rows.count, ids.count) }
            }
        }
        item.isForm = true
        XCTAssertEqual(ReportDesign().rows(item), item.reportRows)
    }

    func testDesignSyncPreservesInspectionAndSignature() throws {
        var prefs = Preferences()
        prefs.signature = Data([1, 2])
        prefs.designs = ["default":ReportDesign(), "forklift":ReportDesign(theme: .minimal)]
        var job = Inspection(asset: "Lift", customer: "", inspector: "A", template: .forklift)
        prefs.applyingDefaults(to: &job)
        prefs.designs?["forklift"]?.theme = .classic
        XCTAssertEqual(job.design?.theme, .minimal)
        let data = try JSONEncoder().encode(prefs.shared)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\"signature\""))
        let settings = try JSONDecoder().decode(SharedSettings.self, from: data)
        var phone = try prefs.applying(SettingsSnapshot(revision: "1", value: settings))
        phone.designs?["forklift"]?.columns = 3
        var web = settings
        web.designs?["default"]?.markup = false
        let remote = SettingsSnapshot(revision: "2", value: web)
        let merged = try phone.merging(remote)
        XCTAssertEqual(merged.designs?["forklift"]?.columns, 3)
        XCTAssertEqual(merged.designs?["default"]?.markup, false)
        XCTAssertEqual(phone.signature, prefs.signature)
        web.designs?["forklift"]?.columns = 1
        XCTAssertThrowsError(try phone.merging(SettingsSnapshot(revision: "3", value: web)))
    }
}
