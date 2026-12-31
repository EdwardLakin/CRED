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

    static func render(_ job: Inspection, draft: Bool, archive: Archive) throws -> Data {
        guard job.readyForApproval, draft || (job.reviewed && job.reviewable && job.signature != nil) else {
            throw Failure.draft
        }
        let design = job.design
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        var missing = false
        let logo = job.business?.logo.flatMap { UIImage(data: $0) }
        if job.business?.logo != nil && logo == nil { throw Failure.missing }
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
                    let modern = design?.theme == .modern
                    let minimal = design?.theme == .minimal
                    if modern {
                        ink.setFill()
                        context.fill(CGRect(x: 36, y: 10, width: 540, height: 56))
                        accent.setFill()
                        let sash = UIBezierPath()
                        sash.move(to: CGPoint(x: 326, y: 66))
                        sash.addLine(to: CGPoint(x: 360, y: 10))
                        sash.addLine(to: CGPoint(x: 381, y: 10))
                        sash.addLine(to: CGPoint(x: 347, y: 66))
                        sash.close()
                        sash.fill()
                    }
                    var left: CGFloat = modern ? 46 : 36
                    if let logo {
                        if modern {
                            UIColor.white.setFill()
                            context.fill(CGRect(x: 43, y: 17, width: 54, height: 42))
                        }
                        draw(logo, in: CGRect(x: modern ? 44 : 36, y: 18, width: 52, height: 40))
                        left = modern ? 106 : 98
                    }
                    if logo == nil, (job.business?.name.trimmed ?? "").isEmpty,
                       let mark = UIImage(named: "CredWordmark", in: .main,
                                          compatibleWith: UITraitCollection(userInterfaceStyle: modern ? .dark : .light)) {
                        mark.draw(in: CGRect(x: left, y: 24, width: 91, height: 28))
                    } else {
                        label(job.reportBrand, left, 28, (modern ? 322 : 385) - left, minimal ? 14 : 17, modern ? .white : ink, bold: true)
                    }
                    label((draft ? "DRAFT" : "REPORT") + "   /   " + job.reportNumber, 386, 21, modern ? 180 : 190, 10, modern ? .white : blue, bold: true, right: true)
                    label(job.date.formatted(date: .long, time: .omitted), 386, 38, modern ? 180 : 190, 10, modern ? .white : muted, right: true)
                    if !minimal { line(66, accent: true) }
                    let header = design?.header.trimmed ?? ""
                    if !header.isEmpty { label(header, 36, 72, 540, 12, blue, bold: true) }
                    label(job.asset, 36, header.isEmpty ? 78 : 87, 540, header.isEmpty ? 27 : 23, ink, bold: true)
                    label(job.customer.isEmpty ? job.templateTitle : job.customer, 36, 118, 315, 12, ink)
                    label(job.itemSummary, 354, 118, 222, 11, muted, bold: true, right: true)
                    line(146, accent: design != nil)
                    line(744, accent: modern)
                    if let design {
                        label(design.footer, 36, 754, 450, 10, muted)
                    } else {
                        label("Prepared with CRED", 36, 754, 145, 10, muted, bold: true)
                        label(job.reportBrand, 190, 754, 310, 10, muted, right: true)
                    }
                    if design?.pageNumbers != false {
                        label("\(number) of \(count)", 505, 754, 71, 10, muted, right: true)
                    }
                    y = 155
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
                if height(job.asset, width: 540, font: .boldSystemFont(ofSize: 27)) > 35 { paragraph(job.asset, bold: true) }
                if height(job.customer, width: 315, font: .systemFont(ofSize: 12)) > 17 { paragraph(job.customer) }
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
                if let asset = job.profile {
                    let full = !asset.compact && (job.findings.count >= 4 || asset.labels.count >= 3 ||
                        job.findings.reduce(0, { $0 + $1.photoIDs.count }) > 5)
                    if let id = asset.cover { assetImage(id, height: full ? 310 : 164) }
                    if full || !asset.populated.isEmpty || asset.cover != nil {
                        paragraph("ASSET  /  " + asset.kind, bold: true)
                        if !job.inspector.isEmpty { paragraph("Inspector   " + job.inspector) }
                        for key in asset.populated { paragraph(key + "   ·   " + (asset.fields[key] ?? "")) }
                    }
                    let reviewed = !asset.summary.isEmpty && asset.summarySource == job.summaryEvidence
                    if full || reviewed {
                        if full || y > 625 { begin() }
                        paragraph("Inspection summary", bold: true)
                        let counts = Severity.allCases.compactMap { rating -> String? in
                            let count = job.findings.filter { $0.severity == rating }.count
                            return count == 0 ? nil : "\(rating.rawValue.capitalized)   \(count)"
                        }
                        paragraph(counts.joined(separator: "      •      "))
                        let areas = Set(job.findings.flatMap { item in
                            item.note.components(separatedBy: "\n").filter { $0.hasPrefix("Area: ") }.map { String($0.dropFirst(6)) }
                        })
                        if !areas.isEmpty { paragraph("Areas   " + areas.sorted().joined(separator: ", ")) }
                        if reviewed { paragraph(asset.summary) }
                        else if full {
                            for item in job.findings {
                                paragraph("•  " + item.displayTitle + "   /   " + (item.severity?.rawValue ?? "unrated"))
                            }
                        }
                        if full { begin() }
                    }
                }
                let nameHeight = height(job.inspector, width: 319, font: .boldSystemFont(ofSize: 14))
                for (index, item) in job.findings.enumerated() {
                    let reserve = job.signature != nil && index == job.findings.count - 1
                        ? ReportLayout.approvalHeight(nameHeight: nameHeight) : 0
                    let title = item.step != nil || item.isForm == true || item.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                        ? item.displayTitle : "Finding \(index + 1)"
                    let heading = title + (item.severity.map { "   ·   " + $0.rawValue.capitalized } ?? "")
                    let stamp = [design?.timestamps == false ? nil : item.recordedAt?.formatted(date: .omitted, time: .shortened), item.countLabel]
                        .compactMap { $0 }.joined(separator: "   /   ")
                    let ordinal = String(format: "%02d", index + 1)
                    let noteWidth: CGFloat = item.photoIDs.count == 1 ? 330 : 540
                    let noteHeight = height(item.note, width: noteWidth, font: .systemFont(ofSize: 12))
                    var layout = ReportLayout.layout(for: item, titleHeight: height(heading, width: 290,
                        font: .boldSystemFont(ofSize: 16)), noteHeight: noteHeight)
                    if let design, layout == .collage || design.fullWidth { layout = .flowing }
                    let block = layout.height(noteHeight: noteHeight)
                    if layout != .flowing {
                        if ReportLayout.breakBeforeItem(y: y, height: block, approval: reserve) { begin() }
                        let single = layout == .single
                        let x: CGFloat = single ? 243 : 36
                        let top = y + (single ? 20 : 11)
                        label(ordinal, x, top, 29, 15, blue, bold: true)
                        label(heading, x + 32, top, 300, 16, ink, bold: true)
                        if single {
                            photo(item.photoIDs[0], item: item, in: CGRect(x: 36, y: y + 8, width: 195, height: 142))
                            label(stamp, x, top + 25, 330, 10, muted)
                        } else {
                            label(stamp, 374, top + 4, 202, 10, muted, right: true)
                            photo(item.photoIDs[0], item: item, in: CGRect(x: 36, y: y + 41, width: 350, height: 235))
                            photo(item.photoIDs[1], item: item, in: CGRect(x: 395, y: y + 41, width: 181, height: 113))
                            photo(item.photoIDs[2], item: item, in: CGRect(x: 395, y: y + 163, width: 181, height: 113))
                        }
                        let rect = CGRect(x: x, y: y + (single ? 69 : 284), width: noteWidth, height: noteHeight + 4)
                        (item.note as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: ink], context: nil)
                        y += block
                    } else {
                        let rows = design?.rows(item) ?? item.reportRows
                        if item.isForm == true && y > 155 { begin() }
                        let headingHeight = height(ordinal + "   " + heading, width: 540, font: .boldSystemFont(ofSize: 16))
                        let stampHeight = height(stamp, width: 540, font: .systemFont(ofSize: 13))
                        let header = 8 + headingHeight + 12 + stampHeight + 12
                        let photos = rows.reduce(CGFloat.zero) { $0 + (item.isForm == true ? 490 : CGFloat($1.height)) + 12 }
                        let note = item.note.isEmpty ? 0 : height(item.note, width: 540, font: .systemFont(ofSize: 13)) + 12
                        let total = header + photos + note
                        let minimum = header + CGFloat(rows.first?.height ?? 0)
                        if ReportLayout.breakBeforeItem(y: y, height: total <= 579 ? total : minimum,
                                                        approval: total <= 579 ? reserve : 0) { begin() }
                        y += 8
                        paragraph(ordinal + "   " + heading, bold: true)
                        paragraph(stamp)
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
                        paragraph(item.note, continued: ordinal + "   " + title + " (continued)")
                    }
                    for (offset, clip) in item.clips.enumerated() {
                        if y + 138 > 730 {
                            begin()
                            paragraph(ordinal + "   " + String(title.prefix(65)) + " (continued)", bold: true)
                        }
                        if !measuring {
                            let frame = CGRect(x: 36, y: y + 8, width: 194, height: 110)
                            if let poster = UIImage(contentsOfFile: archive.poster(clip.id).path) {
                                draw(poster, in: frame)
                            } else { missing = true }
                            label("VIDEO  \(offset + 1) OF \(item.clips.count)", 248, y + 25, 200, 10, muted, bold: true)
                            label(draft ? "Video preview" : "Play video", 248, y + 47, 200, 17, blue, bold: true)
                            if !draft {
                                label("Tap or scan after report sync", 248, y + 75, 210, 11, muted)
                                let qr = CIFilter(name: "CIQRCodeGenerator")
                                qr?.setValue(Data(clip.playback.absoluteString.utf8), forKey: "inputMessage")
                                if let code = qr?.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)),
                                   let bitmap = CIContext().createCGImage(code, from: code.extent) {
                                    context.cgContext.saveGState()
                                    context.cgContext.interpolationQuality = .none
                                    UIImage(cgImage: bitmap).draw(in: CGRect(x: 466, y: y + 14, width: 100, height: 100))
                                    context.cgContext.restoreGState()
                                } else { missing = true }
                                context.setURL(clip.playback, for: CGRect(x: 36, y: y + 4, width: 540, height: 120))
                            }
                        }
                        y += 134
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
                    draw(signatureInk(image), in: CGRect(x: signatureLeft ? 36 : 370, y: y + 10, width: 200, height: 64))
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
