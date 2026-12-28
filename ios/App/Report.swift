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
        guard job.reviewed && job.reviewable else { throw Failure.draft }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("CRED-\(UUID().uuidString).pdf")
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        var missing = false
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            var number = 0
            var y: CGFloat = 0
            func begin() {
                context.beginPage()
                number += 1
                UIColor(red: 0.06, green: 0.16, blue: 0.30, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 612, height: 62))
                let business = job.inspector.isEmpty ? "Inspection report" : job.inspector
                (String(business.prefix(48)) as NSString)
                    .draw(at: CGPoint(x: 36, y: 21), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 15), .foregroundColor: UIColor.white])
                ("CRED    /    \(number)" as NSString).draw(at: CGPoint(x: 502, y: 764),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.darkGray])
                y = 86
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
            paragraph(job.kind.rawValue)
            paragraph(job.asset, bold: true)
            paragraph([job.customer, job.inspector, job.date.formatted()].filter { !$0.isEmpty }.joined(separator: "   /   "))
            for (index, item) in job.findings.enumerated() {
                let title = item.step != nil || item.isForm == true || item.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                    ? item.displayTitle : "Finding \(index + 1)"
                let rows = item.reportRows
                let noteHeight = (item.note as NSString).boundingRect(
                    with: CGSize(width: 540, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: UIFont.systemFont(ofSize: 13)], context: nil).height
                let intro = 82 + ceil(noteHeight)
                let total = intro + CGFloat(rows.reduce(0) { $0 + $1.height + 18 })
                let reserve = total <= 664 ? total : min(664, intro + CGFloat(rows.first?.height ?? 0))
                if y + reserve > 750 { begin() }
                paragraph(title + (item.severity.map { "    ·    " + $0.rawValue.capitalized } ?? ""), bold: true)
                if let date = item.recordedAt { paragraph(date.formatted()) }
                paragraph(item.note)
                for row in rows {
                    let height = CGFloat(row.height)
                    let width: CGFloat = row.ids.count == 1 ? 540 : 264
                    if y + height > 750 { begin(); paragraph(title + "    /    Continued", bold: true) }
                    for (column, id) in row.ids.enumerated() {
                        autoreleasepool {
                            guard let image = UIImage(contentsOfFile: archive.photo(item.displayed(id)).path) else {
                                missing = true
                                return
                            }
                            let scale = min(width / image.size.width, height / image.size.height)
                            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                            let x = 36 + CGFloat(column) * (width + 12) + (width - size.width) / 2
                            image.draw(in: CGRect(x: x, y: y + (height - size.height) / 2,
                                                 width: size.width, height: size.height))
                        }
                    }
                    y += height + 18
                }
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
        guard !missing else { throw Failure.missing }
        try data.write(to: output, options: [.atomic, .completeFileProtection])
        return output
    }
}
