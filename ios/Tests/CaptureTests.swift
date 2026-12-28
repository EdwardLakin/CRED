import XCTest
@testable import InspectionCore

final class CaptureTests: XCTestCase {
    func testWakeAndConfirmation() {
        XCTAssertNil(VoiceIntent.parse("save item", prompted: false))
        XCTAssertNil(VoiceIntent.parse("credit photo", prompted: false))
        XCTAssertNil(VoiceIntent.parse("someone said cred take photo", prompted: false))
        XCTAssertEqual(VoiceIntent.parse("CRED", prompted: false), .wake)
        XCTAssertEqual(VoiceIntent.parse("Cred, what's next?", prompted: false), .next)
        XCTAssertEqual(VoiceIntent.parse("Confirm", prompted: true), .confirm)
        XCTAssertEqual(VoiceIntent.parse("Cred, another photo.", prompted: false), .photo)
        XCTAssertEqual(VoiceIntent.parse("Cred stop listening", prompted: false), .stop)
        for command in ["Approve report", "Export", "Share", "Sign", "Delete inspection", "Save item tomorrow"] {
            XCTAssertEqual(VoiceIntent.parse(command, prompted: true), .unknown)
        }
    }
    func testVerbalCapture() {
        XCTAssertEqual(VoiceIntent.parse("CRED, add finding, severity high, oil leak", prompted: false), .new("severity high, oil leak"))
        XCTAssertEqual(VoiceIntent.parse("Add note: 3.5 mm", prompted: true), .append("3.5 mm"))
        XCTAssertEqual(VoiceIntent.parse("CRED, cancel item", prompted: false), .cancel)
    }
    func testPhotoIdentityAndMarkup() throws {
        let first = UUID(), second = UUID(), third = UUID(), marked = UUID()
        var f = Finding(note: "Leak", severity: .high, photoIDs: [first, second, third])
        f.mark(second, copy: marked)
        f.makeCover(second)
        f.removePhoto(first)
        XCTAssertEqual(f.photoIDs, [second,third])
        XCTAssertEqual(f.displayed(second), marked)
        XCTAssertEqual(f.displayed(third), third)
        XCTAssertEqual(f.requiredFiles, [second,third,marked])
        var job = Inspection(asset: "305", customer: "", inspector: "")
        job.save(f)
        job.approve()
        var restored = try JSONDecoder().decode(Inspection.self, from: JSONEncoder().encode(job))
        XCTAssertEqual(restored, job)
        f.mark(second, copy: nil)
        restored.save(f)
        XCTAssertFalse(restored.reviewed)
        XCTAssertEqual(restored.findings.count, 1)
        XCTAssertEqual(restored.findings.first?.note, "Leak")
        XCTAssertEqual(restored.findings.first?.severity, .high)
        XCTAssertEqual(f.displayed(second), second)
        f.removePhoto(second)
        XCTAssertEqual(f.requiredFiles, [third])
    }
}
