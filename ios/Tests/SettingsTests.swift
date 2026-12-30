import XCTest
@testable import InspectionCore

final class SettingsTests: XCTestCase {
    func rental() -> Checklist {
        Checklist(name: "Rental inspection", sections: [
            ChecklistSection(name: "Bathroom", items: "Flooring, fixtures"),
            ChecklistSection(name: "Kitchen", items: "Sink, cabinets"),
            ChecklistSection(name: "Entry", items: "Door, trim")
        ], requirePhotos: true)
    }

    func testSettingsRoundTripAndLegacyInspector() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = Archive(directory: folder)
        var settings = try archive.loadPreferences(defaultInspector: "Alex")
        XCTAssertEqual(settings.inspector, "Alex")
        XCTAssertEqual(settings.wake, .cred)
        settings.business = Business(name: "Northline Inspections", logo: Data([1,2]))
        settings.signature = Data([4])
        settings.appearance = .dark
        settings.wake = .inspector
        settings.voice = false
        try settings.saveTemplate(rental())
        try archive.writePreferences(settings)
        XCTAssertEqual(try archive.loadPreferences(defaultInspector: ""), settings)
        try Data("bad".utf8).write(to: archive.preferencesURL)
        XCTAssertThrowsError(try archive.loadPreferences(defaultInspector: ""))
    }

    func testTemplateChangesAndValidation() throws {
        var settings = Preferences()
        var template = rental()
        try settings.saveTemplate(template)
        XCTAssertThrowsError(try settings.saveTemplate(rental()))
        template.sections.reverse()
        try settings.saveTemplate(template)
        XCTAssertEqual(settings.templates.count, 1)
        XCTAssertEqual(settings.templates[0].sections[0].name, "Entry")
        template.name = " General "
        XCTAssertThrowsError(try settings.saveTemplate(template))
        template.name = "Rental"
        template.sections[0].items = "Door, door"
        XCTAssertFalse(template.valid)
        template.sections = []
        XCTAssertFalse(template.valid)
    }

    func testVoiceWithNamedItemAndAlternates() {
        XCTAssertEqual(VoiceIntent.parse("CRED, new item, Bathroom flooring", prompted: false), .named("Bathroom flooring"))
        XCTAssertEqual(VoiceIntent.parse("Take another picture", prompted: true), .photo)
        XCTAssertNil(VoiceIntent.parse("CRED, save item", prompted: false, wake: AssistantWake("Inspector")))
        XCTAssertNil(VoiceIntent.parse("Inspectors save item", prompted: false, wake: AssistantWake("Inspector")))
        XCTAssertEqual(VoiceIntent.parse("Inspector, save item", prompted: false, wake: AssistantWake("Inspector")), .confirm)
        XCTAssertEqual(VoiceIntent.parse("Inspector, approve", prompted: false, wake: AssistantWake("Inspector")), .unknown)
    }

    func testGuidanceAndRequiredPhotos() throws {
        let setup = InspectionSetup(checklist: rental(), asset: "Unit 204")
        var job = try XCTUnwrap(setup.makeInspection())
        XCTAssertEqual(job.nextPrompt, "Bathroom Flooring")
        var item = job.namedItem("Bathroom flooring")
        item.dictate("Cracked tile beside the bathtub.")
        job.save(item)
        XCTAssertTrue(job.findings.isEmpty)
        item.photoIDs = [UUID(),UUID(),UUID()]
        job.save(item)
        XCTAssertEqual(job.nextPrompt, "Bathroom fixtures")
        XCTAssertEqual(job.guidedItem("Bathroom Flooring"), item)
        XCTAssertEqual(job.findings[0].note, "Cracked tile beside the bathtub.")
        item.photoIDs = []
        job.save(item)
        XCTAssertEqual(job.findings.first?.photoIDs.count, 3)
    }

    func testSnapshotSurvivesTemplateDeletionAndRebranding() throws {
        var preferences = Preferences(business: Business(name: "Northline", logo: Data([1])))
        try preferences.saveTemplate(rental())
        var job = try XCTUnwrap(InspectionSetup(checklist: preferences.templates.first, asset: "Unit 204").makeInspection())
        job.business = preferences.business
        job.save(Finding(photoIDs: [UUID()]))
        let signed = try XCTUnwrap(job.approvedCopy(inspector: "Alex", ink: Data([1]), confirmed: true))
        preferences.templates.removeAll()
        preferences.business.name = "Other"
        let copy = try JSONDecoder().decode(Inspection.self, from: JSONEncoder().encode(signed))
        XCTAssertEqual(copy.reportBrand, "Northline")
        XCTAssertEqual(copy.reportNumber, signed.reportNumber)
        XCTAssertEqual(copy.templateTitle, "Rental inspection")
        XCTAssertTrue(copy.isApproved)
    }

    func testSampleLayoutAndOverflow() {
        let group = Finding(photoIDs: [UUID(),UUID(),UUID()])
        let single = Finding(photoIDs: [UUID()])
        XCTAssertEqual(ReportLayout.layout(for: group, titleHeight: 20, noteHeight: 16), .collage)
        XCTAssertEqual(ReportLayout.layout(for: single, titleHeight: 20, noteHeight: 36), .single)
        XCTAssertEqual(ReportLayout.layout(for: single, titleHeight: 20, noteHeight: 130), .flowing)
        XCTAssertEqual(ReportLayout.layout(for: group, titleHeight: 50, noteHeight: 16), .flowing)
        let form = Finding(photoIDs: [UUID()], isForm: true)
        XCTAssertEqual(ReportLayout.layout(for: form, titleHeight: 19, noteHeight: 0), .flowing)
        let bottom = 155 + ReportLayout.collage.height(noteHeight: 16) + ReportLayout.single.height(noteHeight: 36)
        XCTAssertLessThanOrEqual(bottom + 72 + 17, 738)
    }
}
