import XCTest
import PDFKit
import UIKit

final class ReportRenderTests: XCTestCase {
    private let archive = Archive(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))

    override func tearDown() { try? FileManager.default.removeItem(at: archive.directory) }

    private func fixture(_ size: CGSize, marked: Bool = false) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.blue.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            if marked {
                UIColor.red.setStroke()
                ctx.cgContext.setLineWidth(8)
                ctx.cgContext.strokeEllipse(in: CGRect(x: 10, y: 10, width: 40, height: 40))
            }
        }
    }

    func testSignedMultiPageReportAndReopen() throws {
        try archive.write([])
        var job = Inspection(asset: "Unit 305", customer: "Test", inspector: "Demo")
        let badge = try XCTUnwrap(fixture(CGSize(width: 140, height: 60)).pngData())
        job.business = Business(name: "Northline", logo: badge)
        let portrait = try XCTUnwrap(fixture(CGSize(width: 640, height: 980)).jpegData(compressionQuality: 0.88))
        let landscape = try XCTUnwrap(fixture(CGSize(width: 980, height: 640)).jpegData(compressionQuality: 0.88))
        for count in [1, 3, 2, 52] {
            var item = Finding(note: "Grouped note number \(count)", name: "Item \(count)")
            for i in 0..<count {
                let id = UUID()
                try (i.isMultiple(of: 2) ? portrait : landscape).write(to: archive.photo(id))
                item.photoIDs.append(id)
            }
            if count == 3 {
                let copy = UUID()
                let mark = try XCTUnwrap(fixture(CGSize(width: 640, height: 980), marked: true).jpegData(compressionQuality: 0.9))
                try mark.write(to: archive.photo(copy))
                item.mark(item.photoIDs[0], copy: copy)
            }
            if count == 52 { item.note += String(repeating: " Long observation.", count: 500) + " ENDNOTE" }
            job.save(item)
        }
        let signed = try XCTUnwrap(job.approvedCopy(inspector: "Demo", ink: badge, confirmed: true))
        let first = try Report.export(signed, archive: archive, signing: true)
        defer { Report.discardExport(first) }
        let pdf = try XCTUnwrap(PDFDocument(url: first))
        XCTAssertGreaterThan(pdf.pageCount, 10)
        let pages = try (0..<pdf.pageCount).map { try XCTUnwrap(pdf.page(at: $0)?.string) }
        XCTAssertTrue(pages.allSatisfy { $0.contains("Northline") })
        XCTAssertTrue(pages.joined().contains("ENDNOTE"))
        XCTAssertTrue(pages.last?.contains("INSPECTOR APPROVAL") == true)
        let second = try Report.export(signed, archive: archive)
        defer { Report.discardExport(second) }
        XCTAssertEqual(try Data(contentsOf: first), try Data(contentsOf: second))
        try FileManager.default.removeItem(at: archive.photo(signed.findings[1].displayed(signed.findings[1].photoIDs[0])))
        XCTAssertThrowsError(try Report.render(signed, draft: false, archive: archive))
    }
}

extension ReportRenderTests {
    func testThreeIndependentPortraitFindingsAndDarkSignature() throws {
        try archive.write([])
        var job = Inspection(asset: "General Test", customer: "Test Customer", inspector: "Tester")
        let portrait = try XCTUnwrap(fixture(CGSize(width: 720, height: 960)).jpegData(compressionQuality: 0.88))
        for _ in 1...3 {
            let id = UUID()
            try portrait.write(to: archive.photo(id))
            job.save(Finding(note: "Tool box", photoIDs: [id]))
        }
        // Simulate white PencilKit strokes on a transparent dark-mode canvas.
        let stroke = UIGraphicsImageRenderer(size: CGSize(width: 140, height: 40)).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 10, y: 16, width: 120, height: 8))
        }
        let bytes = try XCTUnwrap(stroke.pngData())
        let signed = try XCTUnwrap(job.approvedCopy(inspector: "Tester", ink: bytes, confirmed: true))
        let url = try Report.export(signed, archive: archive, signing: true)
        defer { Report.discardExport(url) }
        XCTAssertEqual(url.lastPathComponent, job.exportFilename)
        let pdf = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(pdf.pageCount, 1)
        let page = try XCTUnwrap(pdf.page(at: 0))
        let text = try XCTUnwrap(page.string)
        for i in 1...3 { XCTAssertTrue(text.contains("Finding \(i)")) }
        XCTAssertEqual(text.components(separatedBy: "Tool box").count, 4)
        XCTAssertTrue(text.contains("INSPECTOR APPROVAL"))
        let ref = try XCTUnwrap(page.pageRef)
        let context = try XCTUnwrap(CGContext(data: nil, width: 612, height: 792, bitsPerComponent: 8,
                                             bytesPerRow: 612, space: CGColorSpaceCreateDeviceGray(),
                                             bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 612, height: 792))
        context.drawPDFPage(ref)
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var dark = 0
        for y in 640..<703 {
            for x in 370..<570 where pixels[612*y+x] < 90 { dark += 1 }
        }
        XCTAssertGreaterThan(dark, 300)
    }
}

extension ReportRenderTests {
    func testDesignsRenderAndRespectMarkup() throws {
        try archive.write([])
        let image = try XCTUnwrap(fixture(CGSize(width: 160, height: 96)).pngData())
        let ids = (0..<3).map { _ in UUID() }
        for id in ids { try image.write(to: archive.photo(id)) }
        var job = Inspection(asset: "Vehicle", customer: "", inspector: "Alex")
        var item = Finding(note: "Shared note", photoIDs: ids, name: "Rear bumper")
        item.mark(ids[1], copy: UUID())
        job.save(item)
        job.design = ReportDesign()
        XCTAssertThrowsError(try Report.render(job, draft: true, archive: archive))
        for theme in ReportDesign.Theme.allCases {
            for layout in ReportDesign.Layout.allCases {
                job.design = ReportDesign(theme: theme, layout: layout, markup: false, header: "Inspection", footer: "Northline")
                let signed = try XCTUnwrap(job.approvedCopy(inspector: "Alex", ink: image, confirmed: true))
                let data = try Report.render(signed, draft: false, archive: archive)
                let pdf = try XCTUnwrap(PDFDocument(data: data))
                let text = try XCTUnwrap(pdf.string)
                XCTAssertTrue(text.contains("Northline"))
                XCTAssertEqual(text.components(separatedBy: "Shared note").count, 2)
                XCTAssertTrue(text.contains("INSPECTOR APPROVAL"))
                if layout == .featured { XCTAssertEqual(pdf.pageCount, 1) }
            }
        }
    }
}

extension ReportRenderTests {
    func testCoverSummaryAndOptInIdentificationPages() throws {
        try archive.write([])
        let photo = UUID(), label = UUID()
        let data = try XCTUnwrap(fixture(CGSize(width: 300, height: 200)).jpegData(compressionQuality: 0.8))
        for id in [photo, label] { try data.write(to: archive.photo(id)) }
        var job = Inspection(asset: "Vehicle", customer: "Sample", inspector: "Reviewer")
        job.findings = (1...4).map { Finding(note: "Observation \($0)") }
        job.profile = AssetProfile(kind: "truck", fields: ["Unit": "A123"], cover: photo, labels: [label])
        func document(_ job: Inspection) throws -> PDFDocument {
            try XCTUnwrap(PDFDocument(data: Report.render(job, draft: true, archive: archive)))
        }
        let before = try document(job)
        XCTAssertTrue(before.string?.contains("A123") == true)
        XCTAssertTrue(before.string?.contains("Inspection summary") == true)
        job.profile?.appendix = true
        let after = try document(job)
        XCTAssertEqual(after.pageCount, before.pageCount + 1)
        job.profile?.compact = true
        XCTAssertLessThan(try document(job).pageCount, after.pageCount)
        try FileManager.default.removeItem(at: archive.photo(photo))
        XCTAssertThrowsError(try Report.render(job, draft: true, archive: archive))
    }
}

extension ReportRenderTests {
    func testIndexedPropertyNavigationAndMedia() throws {
        try archive.write([])
        var job = Inspection(asset: "House inspection on 11 Sample Street inspection — 11 Sample Street",
                             customer: "Owner", inspector: "Pat")
        job.profile = AssetProfile(kind: "house", fields: ["Address": "11 Sample Street", "Purpose": "New home inspection"])
        let data = try XCTUnwrap(fixture(CGSize(width: 300, height: 400)).jpegData(compressionQuality: 0.86))
        let clip = VideoClip()
        try data.write(to: archive.poster(clip.id))
        job.save(Finding(note: "Area: Kitchen\nDrawer is warped.\nSuggested next step: Check the guides.", severity: .low, videos: [clip], name: "Warped drawer"))
        for n in 1...4 {
            let ids = (0..<(n == 4 ? 3 : 1)).map { _ in UUID() }
            for id in ids { try data.write(to: archive.photo(id)) }
            job.save(Finding(note: "Observation \(n)", severity: n == 3 ? nil : .medium, photoIDs: ids, name: "Issue \(n)"))
        }
        let signed = try XCTUnwrap(job.approvedCopy(inspector: "Pat", ink: data, confirmed: true))
        let pdf = try XCTUnwrap(PDFDocument(data: Report.render(signed, draft: false, archive: archive)))
        XCTAssertEqual(pdf.pageCount, 4)
        let last = try XCTUnwrap(pdf.page(at: pdf.pageCount - 1))
        for (title, path) in [("Create your own inspection", "sign-up"), ("CRED for Business", "business")] {
            let text = try XCTUnwrap(pdf.findString(title, withOptions: []).first)
            XCTAssertTrue(last.annotations.contains {
                ($0.url ?? ($0.action as? PDFActionURL)?.url)?.absoluteString == "https://credinspections.com/" + path &&
                    $0.bounds.intersects(text.bounds(for: last))
            })
        }
        let first = try XCTUnwrap(pdf.page(at: 0))
        XCTAssertTrue(first.string?.contains("Inspection summary") == true)
        XCTAssertTrue(first.string?.contains("Unrated") == true)
        XCTAssertFalse(pdf.string?.contains("inspection on 11") == true)
        let targets = first.annotations.compactMap { ($0.action as? PDFActionGoTo)?.destination.page ?? $0.destination?.page }
        XCTAssertEqual(targets.map { pdf.index(for: $0) }.sorted(), [1,1,2,2,3])
        let detail = try XCTUnwrap(pdf.page(at: 1))
        XCTAssertTrue(detail.string?.contains("Check the guides.") == true)
        let button = try XCTUnwrap(pdf.findString("Watch inspection video", withOptions: []).first)
        XCTAssertTrue(detail.annotations.contains {
            (($0.action as? PDFActionURL)?.url == clip.playback || $0.url == clip.playback) &&
                $0.bounds.intersects(button.bounds(for: detail))
        })
    }
}
