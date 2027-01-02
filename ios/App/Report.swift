import UIKit
import CoreImage
import PDFKit
import CryptoKit

extension ReportDesign {
    var tint: UIColor {
        let rgb = Int(accent.dropFirst(), radix: 16) ?? 0x145BFF
        return UIColor(red: CGFloat((rgb >> 16) & 255)/255, green: CGFloat((rgb >> 8) & 255)/255,
                       blue: CGFloat(rgb & 255)/255, alpha: 1)
    }
}

enum Report {
    enum Failure: LocalizedError {
        case draft, missing, invalid
        var errorDescription: String? {
            switch self {
            case .draft: return "Review the inspection first."
            case .missing: return "Check the photos, logo and signature. An image could not be read."
            case .invalid: return "The PDF could not be verified. Return to Review and try again."
            }
        }
    }

    static func discardExport(_ file: URL) {
        let parent = file.deletingLastPathComponent()
        guard parent.lastPathComponent.hasPrefix("CRED-export-"),
              parent.deletingLastPathComponent().standardizedFileURL == FileManager.default.temporaryDirectory.standardizedFileURL else { return }
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: parent)
    }

    static func signatureInk(_ image: UIImage) -> UIImage {
        // PencilKit produces a transparent image. Keep its stroke coverage and use fixed dark ink.
        image.withTintColor(UIColor(red: 0.045, green: 0.105, blue: 0.19, alpha: 1), renderingMode: .alwaysOriginal)
    }

    static func export(_ job: Inspection, archive: Archive, signing: Bool = false) throws -> URL {
        guard job.reviewed && job.reviewable && job.signature != nil else { throw Failure.draft }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CRED-export-" + UUID().uuidString, isDirectory: true)
        let output = folder.appendingPathComponent(job.exportFilename)
        let data: Data
        if let id = job.signature?.copyID {
            let saved = archive.signedPDF(id)
            if FileManager.default.fileExists(atPath: saved.path) {
                data = try Data(contentsOf: saved)
                if let receipt = job.web?.approval, receipt.id == id {
                    guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == receipt.pdfHash
                    else { throw SyncFailure.missing }
                }
            } else {
                guard signing, job.web?.approval?.id != id else { throw SyncFailure.missing }
                data = try render(job, draft: false, archive: archive)
                try data.write(to: saved, options: [.atomic, .completeFileProtection])
            }
        } else { data = try render(job, draft: false, archive: archive) }
        guard let document = PDFDocument(data: data), document.pageCount > 0,
              document.page(at: document.pageCount - 1) != nil else { throw Failure.invalid }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        do { try data.write(to: output, options: [.atomic, .completeFileProtection]) }
        catch { discardExport(output); throw error }
        return output
    }


    // PDF link geometry uses the bottom-left page origin, unlike the UIKit drawing code.
    private static func linkRect(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 792 - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func geometry(_ context: CGContext, tint: UIColor) {
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: CGRect(x: 338, y: 52, width: 274, height: 218))
        for i in 0..<16 {
            let x = 352 + CGFloat(i) * 10
            let y = 171 - CGFloat(i) * 3
            context.setStrokeColor(tint.withAlphaComponent(i == 0 ? 0.94 : 0.40).cgColor)
            context.setLineWidth(i == 0 ? 1.6 : 0.7)
            context.move(to: CGPoint(x: x, y: 270))
            context.addLine(to: CGPoint(x: x, y: y))
            context.addLine(to: CGPoint(x: x + 110, y: y - 86))
            context.addLine(to: CGPoint(x: x + 230, y: y))
            context.strokePath()
        }
        for i in 0..<6 {
            let x = 434 + CGFloat(i) * 27
            let y = 224 - CGFloat(i) * 7
            context.setStrokeColor(tint.withAlphaComponent(0.82).cgColor)
            context.move(to: CGPoint(x: x, y: 270))
            context.addLine(to: CGPoint(x: x, y: y))
            context.addLine(to: CGPoint(x: x + 98, y: y - 77))
            context.addLine(to: CGPoint(x: x + 196, y: y))
            context.strokePath()
        }
    }

    private static func priorityColor(_ severity: Severity?) -> UIColor {
        switch severity {
        case .critical: return UIColor(red: 0.68, green: 0.07, blue: 0.16, alpha: 1)
        case .high: return UIColor(red: 0.72, green: 0.23, blue: 0.06, alpha: 1)
        case .medium: return UIColor(red: 0.58, green: 0.32, blue: 0.03, alpha: 1)
        case .low: return UIColor(red: 0.02, green: 0.42, blue: 0.33, alpha: 1)
        case nil: return UIColor(red: 0.31, green: 0.39, blue: 0.49, alpha: 1)
        }
    }

    private static func badge(_ severity: Severity?, x: CGFloat, y: CGFloat) {
        let color = priorityColor(severity)
        color.withAlphaComponent(0.12).setFill()
        UIBezierPath(roundedRect: CGRect(x: x, y: y, width: 68, height: 20), cornerRadius: 10).fill()
        let title = (severity?.rawValue.capitalized ?? "Unrated") as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 10), .foregroundColor: color]
        title.draw(at: CGPoint(x: x + (68 - title.size(withAttributes: attrs).width)/2, y: y + 4), withAttributes: attrs)
    }

    private static func inkOnPaper(_ signature: UIImage) -> UIImage {
        // Flatten only the display copy. Preserve the original signed ink separately.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: signature.size.width * signature.scale, height: signature.size.height * signature.scale)
        return UIGraphicsImageRenderer(size: size, format: format).image { canvas in
            UIColor.white.setFill()
            canvas.fill(CGRect(origin: .zero, size: size))
            signatureInk(signature).draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func render(_ job: Inspection, draft: Bool, archive: Archive) throws -> Data {
        guard job.readyForApproval, draft || (job.reviewed && job.reviewable && job.signature != nil) else {
            throw Failure.draft
        }
        let design = job.design
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        var missing = false
        let logo = job.business?.logo.flatMap { UIImage(data: $0) }
        if job.business?.logo != nil && logo == nil { throw Failure.missing }
        let indexed = job.includesIndex
        var destinations: [Int: Int] = [:]
        var renderedPages = 0
        // Measure pagination without decoding evidence, then draw the numbered pages.
        var count = 0
        func pass(measuring: Bool) -> Data {
            UIGraphicsPDFRenderer(bounds: page).pdfData { context in
                var number = 0
                var y: CGFloat = 0
                let ink = UIColor(red: 0.045, green: 0.105, blue: 0.19, alpha: 1)
                let accent = design?.tint ?? UIColor(red: 0.035, green: 0.31, blue: 0.98, alpha: 1)
                var white: CGFloat = 0
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
                accent.getRed(&r, green: &g, blue: &b, alpha: &white)
                let blue = 0.21*r + 0.72*g + 0.07*b > 0.55 ? ink : accent
                let muted = UIColor(red: 0.30, green: 0.38, blue: 0.51, alpha: 1)
                func line(_ top: CGFloat, accent: Bool = false) {
                    (accent ? (design?.tint ?? blue) : UIColor(white: 0.86, alpha: 1)).setFill()
                    context.fill(CGRect(x: 36, y: top, width: 540, height: accent ? 2 : 1))
                }
                func label(_ text: String, _ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ size: CGFloat,
                           _ color: UIColor, bold: Bool = false, right: Bool = false) {
                    let style = NSMutableParagraphStyle()
                    style.alignment = right ? .right : .left
                    style.lineBreakMode = .byTruncatingTail
                    (text as NSString).draw(in: CGRect(x: x, y: top, width: width, height: size * 1.4), withAttributes: [
                        .font: UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular),
                        .foregroundColor: color, .paragraphStyle: style
                    ])
                }
                func draw(_ image: UIImage, in rect: CGRect) {
                    let scale = min(rect.width / image.size.width, rect.height / image.size.height)
                    let w = image.size.width * scale
                    let h = image.size.height * scale
                    let target = CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
                    context.cgContext.saveGState()
                    UIBezierPath(roundedRect: target, cornerRadius: 3).addClip()
                    image.draw(in: target)
                    context.cgContext.restoreGState()
                }
                func begin() {
                    context.beginPage()
                    number += 1
                    if measuring { count = number } else { renderedPages = number }
                    if !measuring && number == 1 && indexed {
                        context.addDestination(withName: "overview", at: CGPoint(x: 0, y: 792))
                    }
                    let hero = indexed && number == 1
                    let modern = design == nil || design?.theme == .modern
                    let dark = modern && hero
                    let foreground: UIColor = dark ? .white : ink
                    if hero {
                        (dark ? ink : accent.withAlphaComponent(0.065)).setFill()
                        context.fill(CGRect(x: 0, y: 0, width: 612, height: 270))
                        if let cover = job.profile?.cover {
                            if !measuring {
                                if let image = photoPreview(archive, cover, size: 1200) {
                                    draw(image, in: CGRect(x: 363, y: 62, width: 213, height: 185))
                                } else { missing = true }
                            }
                        } else if design?.theme != .minimal {
                            geometry(context.cgContext, tint: dark ? UIColor(red: 0.43, green: 0.76, blue: 1, alpha: 1) : accent)
                        }
                    }
                    var left: CGFloat = 36
                    if let logo {
                        draw(logo, in: CGRect(x: 36, y: 20, width: 40, height: 34))
                        left = 84
                    }
                    label(job.reportBrand, left, 26, 318 - left, 16, foreground, bold: true)
                    let identity = (draft ? "DRAFT" : "REPORT") + "   /   " + job.reportNumber
                    let date = job.date.formatted(date: .long, time: .omitted)
                    let header = design?.header.trimmed ?? ""
                    if hero {
                        label(identity, 331, 28, 245, 10, foreground, bold: true, right: true)
                        if !header.isEmpty { label(header, 36, 65, 300, 11, foreground) }
                        label(job.reportPurpose.uppercased(), 36, 88, 310, 11, dark ? .white : blue, bold: true)
                        let title = job.reportTitle as NSString
                        let size: CGFloat = title.size(withAttributes: [.font: UIFont.boldSystemFont(ofSize: 36)]).width > 302 ? 24 : 36
                        let style = NSMutableParagraphStyle()
                        style.lineBreakMode = .byTruncatingTail
                        title.draw(with: CGRect(x: 35, y: 111, width: 308, height: 62),
                                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                   attributes: [.font: UIFont.boldSystemFont(ofSize: size), .foregroundColor: foreground,
                                                .paragraphStyle: style], context: nil)
                        label(date, 36, 180, 302, 14, foreground)
                        if !job.customer.isEmpty { label(job.customer, 36, 204, 305, 12, foreground) }
                        label(job.itemSummary, 36, 234, 315, 11, foreground, bold: true)
                        y = 292
                    } else {
                        label(job.reportTitle, 318, 20, 258, 12, ink, bold: true, right: true)
                        label(date + "   /   " + identity, 297, 39, 279, 9, muted, right: true)
                        if !header.isEmpty { label(header, 36, 56, 540, 10, blue) }
                        let edge: CGFloat = header.isEmpty ? 66 : 74
                        line(edge, accent: design?.theme != .minimal)
                        y = edge + 12
                        if !indexed && number == 1 {
                            label(job.reportPurpose, 36, y, 305, 13, blue, bold: true)
                            label(job.itemSummary, 322, y, 254, 10, muted, right: true)
                            y += 23
                            if !job.customer.isEmpty { paragraph(job.customer) }
                            if job.profile == nil { y = max(y, 150) }
                        }
                    }
                    line(744)
                    let last = !measuring && number == count
                    let footerY: CGFloat = last ? 748 : 755
                    let footer = design?.footer ?? "Prepared with CRED"
                    if !last || footer != "Prepared with CRED" {
                        label(footer, 36, footerY, indexed ? 258 : 440, 10, muted)
                    }
                    if indexed && number > 1 {
                        label("Back to summary", 302, footerY, 140, 10, blue, bold: true)
                        if !measuring {
                            context.setDestinationWithName("overview", for: linkRect(CGRect(x: 295, y: 745, width: 135, height: last ? 18 : 34)))
                        }
                    }
                    if design?.pageNumbers != false {
                        label("\(number) of \(count)", 486, footerY, 90, 10, muted, right: true)
                    }
                    if last {
                        // Give each action its own column. Draw the complete string so a
                        // truncating label cannot silently shorten a PDF link.
                        label("Created with CRED", 36, 764, 235, 9, ink, bold: true)
                        label("Voice-powered inspections and professional reporting.", 36, 776, 235, 8, muted)
                        func link(_ title: String, _ path: String, x: CGFloat, width: CGFloat) {
                            let rect = CGRect(x: x, y: 764, width: width, height: 25)
                            let font = UIFont.boldSystemFont(ofSize: 10)
                            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: blue]
                            let size = (title as NSString).size(withAttributes: attributes)
                            let origin = CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
                            (title as NSString).draw(at: origin, withAttributes: attributes)
                            context.setURL(URL(string: "https://cred.profixiq.com/" + path)!, for: linkRect(rect))
                        }
                        link("Create your own inspection", "sign-up", x: 276, width: 166)
                        link("CRED for Business", "business", x: 450, width: 126)
                    }
                }
                func paragraph(_ text: String, bold: Bool = false, continued: String? = nil) {
                    guard !text.isEmpty else { return }
                    let storage = NSTextStorage(string: text, attributes: [
                        .font: bold ? UIFont.boldSystemFont(ofSize: 16) : UIFont.systemFont(ofSize: 13),
                        .foregroundColor: UIColor.black
                    ])
                    let manager = NSLayoutManager()
                    storage.addLayoutManager(manager)
                    var end = 0
                    while end < manager.numberOfGlyphs {
                        if y > 708 {
                            begin()
                            if let continued {
                                label(continued, 36, y, 540, 12, ink, bold: true)
                                y += 24
                            }
                        }
                        let container = NSTextContainer(size: CGSize(width: 540, height: 734 - y))
                        container.lineFragmentPadding = 0
                        manager.addTextContainer(container)
                        let range = manager.glyphRange(for: container)
                        guard range.length > 0 else { missing = true; return }
                        manager.drawGlyphs(forGlyphRange: range, at: CGPoint(x: 36, y: y))
                        y += manager.usedRect(for: container).height + 12
                        end = NSMaxRange(range)
                        if end < manager.numberOfGlyphs { y = 735 }
                    }
                }
                begin()
                func height(_ text: String, width: CGFloat, font: UIFont) -> CGFloat {
                    ceil((text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                        options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil).height)
                }
                if height(job.reportTitle, width: indexed ? 308 : 258, font: .boldSystemFont(ofSize: indexed ? 24 : 12)) > (indexed ? 60 : 16) {
                    paragraph(job.reportTitle, bold: true)
                }
                if indexed && height(job.customer, width: 305, font: .systemFont(ofSize: 12)) > 16 { paragraph(job.customer) }
                func photo(_ id: UUID, item: Finding, in rect: CGRect) {
                    guard !measuring else { return }
                    autoreleasepool {
                        let size = ReportLayout.pixelLimit(width: rect.width, height: rect.height, form: item.isForm == true)
                        guard let image = photoPreview(archive, design?.markup == false ? id : item.displayed(id), size: size) else {
                            missing = true
                            return
                        }
                        draw(image, in: rect)
                    }
                }
                func assetImage(_ id: UUID, height h: CGFloat) {
                    if y + h > 730 { begin() }
                    if !measuring {
                        autoreleasepool {
                            guard let image = photoPreview(archive, id, size: 2000) else { missing = true; return }
                            draw(image, in: CGRect(x: 36, y: y, width: 540, height: h))
                        }
                    }
                    y += h + 14
                }
                let asset = job.profile
                if !indexed, let id = asset?.cover { assetImage(id, height: 128) }
                if indexed {
                    label("Inspection summary", 36, y, 370, 22, ink, bold: true)
                    label("Select a finding for details", 383, y + 8, 193, 10, muted, right: true)
                    y += 40
                }
                if let asset {
                    for key in asset.populated {
                        let value = asset.fields[key] ?? ""
                        if indexed && ((key == "Address" && value.trimmed == job.reportTitle) ||
                                       (key == "Purpose" && value.trimmed == job.reportPurpose) ||
                                       (key == "Customer" && value.trimmed == job.customer)) { continue }
                        paragraph(key + "   ·   " + value)
                    }
                    if !asset.summary.isEmpty && asset.summarySource == job.summaryEvidence {
                        if !indexed { paragraph("Inspection summary", bold: true) }
                        paragraph(asset.summary)
                    }
                }
                if indexed {
                    if y + 170 > 726 { begin() }
                    let unrated = job.findings.filter { $0.severity == nil }.count
                    if unrated > 0 {
                        paragraph(unrated == 1 ? "One finding has no priority rating." :
                            "\(unrated) findings have no priority rating.")
                    }
                    let levels: [Severity?] = [.critical, .high, .medium, .low, nil]
                    let groups = levels.filter { level in job.findings.contains { $0.severity == level } }
                    let span = 540 / CGFloat(max(1, groups.count))
                    for (offset, level) in groups.enumerated() {
                        let total = job.findings.filter { $0.severity == level }.count
                        let x = 36 + CGFloat(offset) * span
                        let color = priorityColor(level)
                        color.setFill()
                        context.fill(CGRect(x: x, y: y, width: span - 4, height: 4))
                        label("\(total)  " + (level?.rawValue.capitalized ?? "Unrated"), x, y + 12, span - 3, 11, color, bold: true)
                    }
                    y += 53
                    let located = job.findings.contains { !$0.reportArea.isEmpty }
                    func columns() {
                        label("NO.", 36, y, 32, 9, muted)
                        label("FINDING", 72, y, 200, 9, muted)
                        if located { label("LOCATION", 302, y, 106, 9, muted) }
                        label("PRIORITY", 425, y, 72, 9, muted)
                        if design?.pageNumbers != false { label("PAGE", 512, y, 40, 9, muted) }
                        y += 22
                    }
                    columns()
                    for (i, item) in job.findings.enumerated() {
                        let title = item.reportHeading(i + 1)
                        let width: CGFloat = located ? 216 : 337
                        let font = UIFont.boldSystemFont(ofSize: 11.5)
                        let h = max(42, min(60, height(title, width: width, font: font) + 18))
                        if y + h > 729 {
                            begin()
                            paragraph("Inspection summary (continued)", bold: true)
                            columns()
                        }
                        line(y)
                        let mid = y + h / 2
                        label(String(format: "%02d", i + 1), 36, mid - 7, 32, 11, blue, bold: true)
                        let th = min(h - 12, height(title, width: width, font: font) + 3)
                        (title as NSString).draw(with: CGRect(x: 72, y: mid - th/2, width: width, height: th),
                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                            attributes: [.font: font, .foregroundColor: ink], context: nil)
                        if located { label(item.reportArea.isEmpty ? "—" : item.reportArea, 302, mid - 7, 111, 11, ink) }
                        badge(item.severity, x: 425, y: mid - 10)
                        if !measuring {
                            if let target = destinations[i], design?.pageNumbers != false {
                                label(String(target), 519, mid - 7, 30, 11, ink)
                            }
                            context.setDestinationWithName("finding-\(i)", for: linkRect(CGRect(x: 36, y: y, width: 540, height: h)))
                        }
                        label("›", 557, mid - 13, 18, 18, blue, bold: true)
                        y += h
                    }
                    line(y)
                    if y < 698 && !job.inspector.isEmpty { label("Inspector   ·   " + job.inspector, 36, y + 13, 540, 11, muted) }
                    begin()
                }
                func video(_ clip: VideoClip, ordinal: String, offset: Int, total: Int, stamp: String, text: String = "") {
                    if y + 201 > 733 {
                        begin()
                        label(ordinal + "   /   Video evidence", 36, y, 540, 12, ink, bold: true)
                        y += 25
                    }
                    if !measuring {
                        let frame = CGRect(x: 36, y: y, width: 256, height: 144)
                        ink.setFill()
                        context.fill(frame)
                        if let poster = UIImage(contentsOfFile: archive.poster(clip.id).path) {
                            draw(poster, in: frame)
                        } else { missing = true }
                        blue.setFill()
                        context.fill(CGRect(x: 36, y: y + 144, width: 256, height: 31))
                        label(draft ? "Video preview" : "▶   Watch inspection video", 49, y + 152, 235, 12, .white, bold: true)
                        label("VIDEO \(offset + 1) OF \(total)    /    " + stamp, 36, y + 181, 260, 9, muted)
                        if !text.isEmpty {
                            label("OBSERVATION", 314, y + 4, 262, 10, blue, bold: true)
                            (text as NSString).draw(with: CGRect(x: 314, y: y + 24, width: 262, height: 68),
                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                attributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: ink], context: nil)
                        }
                        if !draft {
                            let qr = CIFilter(name: "CIQRCodeGenerator")
                            qr?.setValue(Data(clip.playback.absoluteString.utf8), forKey: "inputMessage")
                            let rect = CGRect(x: 317, y: y + (text.isEmpty ? 45 : 99), width: 82, height: 82)
                            if let code = qr?.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)),
                               let bitmap = CIContext().createCGImage(code, from: code.extent) {
                                context.cgContext.saveGState()
                                context.cgContext.interpolationQuality = .none
                                UIImage(cgImage: bitmap).draw(in: rect)
                                context.cgContext.restoreGState()
                            } else { missing = true }
                            label("Scan to watch", 414, rect.midY - 15, 160, 12, ink, bold: true)
                            label("or tap the video.", 414, rect.midY + 3, 160, 11, muted)
                            context.setURL(clip.playback, for: linkRect(CGRect(x: 36, y: y, width: 256, height: 175)))
                            context.setURL(clip.playback, for: linkRect(rect))
                        }
                    }
                    y += 203
                }
                let nameHeight = height(job.inspector, width: 319, font: .boldSystemFont(ofSize: 14))
                for (index, item) in job.findings.enumerated() {
                    let reserve = job.signature != nil && index == job.findings.count - 1
                        ? ReportLayout.approvalHeight(nameHeight: nameHeight) : 0
                    let stamp = [design?.timestamps == false ? nil : item.recordedAt?.formatted(date: .omitted, time: .shortened), item.countLabel]
                        .compactMap { $0 }.joined(separator: "   /   ")
                    let ordinal = String(format: "%02d", index + 1)
                    if !indexed && item.photoIDs.isEmpty && item.clips.isEmpty && item.name?.trimmed.isEmpty != false && item.step == nil && item.reportSections.action.isEmpty {
                        if y + 78 > 730 { begin() }
                        label(ordinal + "   /   " + stamp, 36, y + 7, 460, 10, blue, bold: true)
                        badge(item.severity, x: 508, y: y + 4)
                        y += 30
                        paragraph(item.note, continued: ordinal + " (continued)")
                        if y < 738 { line(y) }
                        continue
                    }
                    let keepNumber = !indexed && item.step == nil && item.isForm != true &&
                        item.name?.trimmed.isEmpty != false && item.photoIDs.count == 1
                    let title = keepNumber ? "Finding \(index + 1)" : item.reportHeading(index + 1)
                    let sections = item.reportSections
                    let observation = sections.observation
                    let actionHeight: CGFloat = sections.action.isEmpty ? 0 :
                        height(sections.action, width: 540, font: .systemFont(ofSize: 13)) + 41
                    let noteWidth: CGFloat = 317
                    let noteHeight = height(observation, width: noteWidth, font: .systemFont(ofSize: 12))
                    let one = item.photoIDs.count == 1 && item.isForm != true
                    let side = one && (design == nil || design?.fullWidth == false)
                    let compact = !indexed && side && noteHeight <= 72 && item.clips.isEmpty &&
                        height(ordinal + "   " + title, width: 255, font: .boldSystemFont(ofSize: 15)) <= 20
                    let besideVideo = item.photoIDs.isEmpty && !item.clips.isEmpty && !observation.isEmpty &&
                        height(observation, width: 262, font: .systemFont(ofSize: 12)) <= 63
                    let rows: [PhotoRow]
                    if indexed && design == nil && item.photoIDs.count == 3 && item.isForm != true {
                        rows = [PhotoRow(ids: item.photoIDs, height: 229)]
                    } else { rows = design?.rows(item) ?? item.reportRows }
                    let besidePhoto = !compact && side && noteHeight <= 198
                    let titleHeight = height(title, width: 447, font: .boldSystemFont(ofSize: 20))
                    let head = 54 + min(56, titleHeight)
                    let note = observation.isEmpty || besideVideo ? 0 : height(observation, width: 540, font: .systemFont(ofSize: 13)) + 16
                    let photos = rows.reduce(CGFloat.zero) { $0 + (item.isForm == true ? 490 : CGFloat($1.height)) + 12 }
                    let videoHeight = CGFloat(item.clips.count) * 203
                    let content = besidePhoto ? CGFloat(245) : photos + note
                    let block: CGFloat = (compact ? 158 : head + content + videoHeight) + actionHeight
                    let first: CGFloat = besidePhoto ? 245 : (item.isForm == true ? 490 : CGFloat(rows.first?.height ?? 0))
                    let start = head + max(first, first == 0 && !item.clips.isEmpty ? 203 : 38)
                    let required = block <= 640 ? block : start
                    let approval = block + reserve <= 640 ? reserve : 0
                    if (item.isForm == true && y > 120) || (y > 90 && y + required + approval > 730) { begin() }
                    if measuring { destinations[index] = number }
                    else if indexed {
                        context.addDestination(withName: "finding-\(index)", at: CGPoint(x: 0, y: 792 - max(0, y - 15)))
                    }
                    if compact {
                        photo(item.photoIDs[0], item: item, in: CGRect(x: 36, y: y + 8, width: 189, height: 142))
                        label(ordinal + "   " + title, 243, y + 17, 255, 15, ink, bold: true)
                        badge(item.severity, x: 508, y: y + 16)
                        label(stamp, 243, y + 44, 325, 10, muted)
                        (observation as NSString).draw(with: CGRect(x: 243, y: y + 65, width: noteWidth, height: noteHeight + 6),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: ink], context: nil)
                        y += 158
                    } else {
                        let area = item.reportArea.isEmpty ? "FINDING" : item.reportArea.uppercased()
                        label(ordinal + "   /   " + area, 36, y + 10, 226, 10, blue, bold: true)
                        label(stamp, 264, y + 10, 230, 10, muted, right: true)
                        badge(item.severity, x: 508, y: y + 6)
                        y += 30
                        if titleHeight > 56 {
                            paragraph(title, bold: true)
                        } else {
                            (title as NSString).draw(with: CGRect(x: 36, y: y, width: 447, height: titleHeight + 5),
                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                attributes: [.font: UIFont.boldSystemFont(ofSize: 20), .foregroundColor: ink], context: nil)
                            y += titleHeight + 16
                        }
                        if besidePhoto && y + 245 <= 734 {
                            photo(item.photoIDs[0], item: item, in: CGRect(x: 36, y: y, width: 195, height: 230))
                            label("OBSERVATION", 250, y + 4, 320, 10, blue, bold: true)
                            let body = observation.isEmpty ? "See attached photo." : observation
                            (body as NSString).draw(with: CGRect(x: 250, y: y + 25, width: noteWidth, height: 205),
                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                attributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: ink], context: nil)
                            y += 245
                        } else {
                            for row in rows {
                                let h = item.isForm == true ? CGFloat(490) : CGFloat(row.height)
                                let width = 552 / CGFloat(row.ids.count) - 12
                                if y + h > 734 {
                                    begin()
                                    label(ordinal + "   " + title + " (continued)", 36, y, 540, 12, ink, bold: true)
                                    y += 24
                                }
                                for (column, id) in row.ids.enumerated() {
                                    let x = 36 + CGFloat(column) * (width + 12)
                                    photo(id, item: item, in: CGRect(x: x, y: y, width: width, height: h))
                                }
                                y += h + 12
                            }
                            if !besideVideo { paragraph(observation, continued: ordinal + "   " + title + " (continued)") }
                        }
                    }
                    for (offset, clip) in item.clips.enumerated() {
                        video(clip, ordinal: ordinal, offset: offset, total: item.clips.count, stamp: stamp,
                              text: offset == 0 && besideVideo ? observation : "")
                    }
                    if !sections.action.isEmpty {
                        if y + min(actionHeight, 640) > 733 {
                            begin()
                            label(ordinal + "   " + title + " (continued)", 36, y, 540, 12, ink, bold: true)
                            y += 24
                        }
                        label("SUGGESTED NEXT STEP", 36, y, 540, 10, blue, bold: true)
                        y += 20
                        paragraph(sections.action, continued: ordinal + "   " + title + " (continued)")
                    }
                    if y < 738 { line(y) }
                }
                if let asset = job.profile, asset.appendix {
                    for (index, id) in asset.labels.enumerated() {
                        begin()
                        paragraph("Identification  /  \(index + 1) of \(asset.labels.count)", bold: true)
                        assetImage(id, height: 425)
                    }
                }
                if let signature = job.signature {
                    guard let image = UIImage(data: signature.image) else { missing = true; return }
                    if y + ReportLayout.approvalHeight(nameHeight: nameHeight) > 734 { begin() }
                    let signatureLeft = design?.signatureLeft == true
                    let textX: CGFloat = signatureLeft ? 251 : 36
                    label("INSPECTOR APPROVAL", textX, y + 16, 320, 10, blue, bold: true)
                    draw(inkOnPaper(image), in: CGRect(x: signatureLeft ? 36 : 370, y: y + 10, width: 200, height: 64))
                    if nameHeight <= 36 {
                        (job.inspector as NSString).draw(in: CGRect(x: textX, y: y + 34, width: 319, height: nameHeight + 3),
                            withAttributes: [.font: UIFont.boldSystemFont(ofSize: 14), .foregroundColor: ink])
                        y += 40 + nameHeight
                    } else {
                        y += 75
                        paragraph(job.inspector, bold: true)
                    }
                    if y > 720 { begin() }
                    label("Approved " + signature.date.formatted(date: .long, time: .shortened), textX, y, 325, 10, muted)
                }
            }
        }
        _ = pass(measuring: true)
        guard !missing else { throw Failure.missing }
        let data = pass(measuring: false)
        guard !missing else { throw Failure.missing }
        guard count > 0, renderedPages == count, PDFDocument(data: data)?.pageCount == count else { throw Failure.invalid }
        return data
    }
}
