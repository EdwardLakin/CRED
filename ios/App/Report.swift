import UIKit

enum Report {
    enum Failure: LocalizedError {
        case draft, missing
        var errorDescription: String? {
            switch self {
            case .draft: return "Review the inspection first."
            case .missing: return "A photo cannot be read. Export stopped to prevent missing evidence."
            }
        }
    }

    static func export(_ job: Inspection) throws -> URL {
        guard job.reviewed && job.reviewable && job.signature != nil else { throw Failure.draft }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("CRED-\(UUID().uuidString).pdf")
        let data = try render(job, draft: false)
        try data.write(to: output, options: [.atomic, .completeFileProtection])
        return output
    }

    static func render(_ job: Inspection, draft: Bool) throws -> Data {
        guard job.readyForApproval, draft || (job.reviewed && job.reviewable && job.signature != nil) else {
            throw Failure.draft
        }
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        var missing = false
        // Measure pagination without decoding evidence, then draw the numbered pages.
        var count = 0
        func pass(measuring: Bool) -> Data {
            UIGraphicsPDFRenderer(bounds: page).pdfData { context in
                var number = 0
                var y: CGFloat = 0
                func begin() {
                    context.beginPage()
                    number += 1
                    if measuring { count = number }
                    let ink = UIColor(red: 0.045, green: 0.105, blue: 0.19, alpha: 1)
                    func label(_ text: String, _ rect: CGRect, _ size: CGFloat, _ alignment: NSTextAlignment) {
                        let style = NSMutableParagraphStyle()
                        style.alignment = alignment
                        style.lineBreakMode = .byTruncatingTail
                        (text as NSString).draw(in: rect, withAttributes: [
                            .font: UIFont.systemFont(ofSize: size, weight: size > 12 ? .bold : .regular),
                            .foregroundColor: ink, .paragraphStyle: style
                        ])
                    }
                    label(draft ? "CRED    /    DRAFT" : "CRED", CGRect(x: 36, y: 24, width: 540, height: 26), 18, .center)
                    label(job.asset, CGRect(x: 36, y: 60, width: 540, height: 40), 28, .left)
                    UIColor(red: 0.035, green: 0.31, blue: 0.98, alpha: 1).setFill()
                    context.fill(CGRect(x: 36, y: 106, width: 540, height: 3))
                    UIColor.lightGray.setFill()
                    context.fill(CGRect(x: 36, y: 754, width: 540, height: 1))
                    label(job.asset, CGRect(x: 36, y: 762, width: 396, height: 18), 11, .left)
                    label("Page \(number) of \(count)", CGRect(x: 440, y: 762, width: 136, height: 18), 11, .right)
                    y = 124
                }
                func paragraph(_ text: String, bold: Bool = false) {
                    guard !text.isEmpty else { return }
                    let storage = NSTextStorage(string: text, attributes: [
                        .font: bold ? UIFont.boldSystemFont(ofSize: 16) : UIFont.systemFont(ofSize: 13),
                        .foregroundColor: UIColor.black
                    ])
                    let manager = NSLayoutManager()
                    storage.addLayoutManager(manager)
                    var end = 0
                    while end < manager.numberOfGlyphs {
                        if y > 708 { begin() }
                        let container = NSTextContainer(size: CGSize(width: 540, height: 750 - y))
                        container.lineFragmentPadding = 0
                        manager.addTextContainer(container)
                        let range = manager.glyphRange(for: container)
                        guard range.length > 0 else { missing = true; return }
                        manager.drawGlyphs(forGlyphRange: range, at: CGPoint(x: 36, y: y))
                        y += manager.usedRect(for: container).height + 12
                        end = NSMaxRange(range)
                        if end < manager.numberOfGlyphs { begin() }
                    }
                }
                begin()
                if job.asset.count > 30 { paragraph(job.asset, bold: true) }
                paragraph([job.kind.rawValue, job.customer, job.inspector, job.date.formatted()].filter { !$0.isEmpty }.joined(separator: "   /   "))
                func photo(_ id: UUID, item: Finding, in rect: CGRect) {
                    guard !measuring else { return }
                    autoreleasepool {
                        guard let image = UIImage(contentsOfFile: archive.photo(item.displayed(id)).path) else {
                            missing = true
                            return
                        }
                        let scale = min(rect.width / image.size.width, rect.height / image.size.height)
                        let w = image.size.width * scale
                        let h = image.size.height * scale
                        image.draw(in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
                    }
                }
                for (index, item) in job.findings.enumerated() {
                    let title = item.step != nil || item.isForm == true || item.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                        ? item.displayTitle : "Finding \(index + 1)"
                    let rows = item.reportRows
                    let noteHeight = (item.note as NSString).boundingRect(
                        with: CGSize(width: 540, height: .greatestFiniteMagnitude),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: [.font: UIFont.systemFont(ofSize: 13)], context: nil).height
                    let intro = 82 + ceil(noteHeight)
                    let collage = item.isForm != true && item.photoIDs.count == 3
                    let photoHeight: CGFloat = collage ? 310 : CGFloat(rows.reduce(0) { $0 + $1.height + 18 })
                    let total = intro + photoHeight
                    let reserve = total <= 626 ? total : min(626, 82 + (collage ? 310 : CGFloat(rows.first?.height ?? 0)))
                    if y + reserve > 750 && y > 124 { begin() }
                    paragraph(title + (item.severity.map { "    ·    " + $0.rawValue.capitalized } ?? ""), bold: true)
                    if let date = item.recordedAt { paragraph(date.formatted()) }
                    if collage {
                        if y + 310 > 750 { begin() }
                        photo(item.photoIDs[0], item: item, in: CGRect(x: 36, y: y, width: 352, height: 292))
                        photo(item.photoIDs[1], item: item, in: CGRect(x: 400, y: y, width: 176, height: 140))
                        photo(item.photoIDs[2], item: item, in: CGRect(x: 400, y: y + 152, width: 176, height: 140))
                        y += 310
                    } else {
                        for row in rows {
                            let height = CGFloat(row.height)
                            let width: CGFloat = row.ids.count == 1 ? 540 : 264
                            if y + height > 750 { begin(); paragraph("Continued · " + String(title.prefix(32)), bold: true) }
                            for (column, id) in row.ids.enumerated() {
                                let x = 36 + CGFloat(column) * (width + 12)
                                photo(id, item: item, in: CGRect(x: x, y: y, width: width, height: height))
                            }
                            y += height + 18
                        }
                    }
                    paragraph(item.note)
                }
                if let signature = job.signature {
                    guard let image = UIImage(data: signature.image) else { missing = true; return }
                    if y > 570 { begin() }
                    paragraph("Signed by " + job.inspector, bold: true)
                    paragraph(signature.date.formatted())
                    if y > 640 { begin() }
                    let scale = min(300 / image.size.width, 100 / image.size.height)
                    image.draw(in: CGRect(x: 36, y: y, width: image.size.width * scale, height: image.size.height * scale))
                }
            }
        }
        _ = pass(measuring: true)
        guard !missing else { throw Failure.missing }
        let data = pass(measuring: false)
        guard !missing else { throw Failure.missing }
        return data
    }
}
