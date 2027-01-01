import SwiftUI
import PDFKit

enum DesignSample {
    static let photos: [UIImage] = {
        guard let source = UIImage(named: "ReportSample.jpg")?.cgImage else { return [] }
        let w = CGFloat(source.width), h = CGFloat(source.height) / 2
        return [CGRect(x: 0, y: 0, width: w, height: h),
                CGRect(x: 0, y: h, width: w/2, height: h),
                CGRect(x: w/2, y: h, width: w/2, height: h)].compactMap { rect in
            source.cropping(to: rect).map { UIImage(cgImage: $0) }
        }
    }()

    static let marked: UIImage? = {
        guard photos.count == 3 else { return nil }
        let image = photos[1], size = image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            image.draw(at: .zero)
            UIColor.systemOrange.setStroke()
            ctx.cgContext.setLineWidth(10)
            ctx.cgContext.strokeEllipse(in: CGRect(x: size.width*0.31, y: size.height*0.2,
                                                  width: size.width*0.41, height: size.height*0.6))
        }
    }()

    static func preview(_ design: ReportDesign, business: Business) throws -> URL {
        guard photos.count == 3, let marked else { throw Report.Failure.missing }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CRED-sample-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let archive = Archive(directory: root)
        do {
            var job = Inspection(asset: "Vehicle inspection", customer: "2022 Ford F-150", inspector: "Sample inspector")
            job.profile = AssetProfile(kind: "vehicle", fields: ["Purpose": "Vehicle inspection"])
            job.business = business.name.trimmed.isEmpty && business.logo == nil ? Business(name: "NORTHLINE") : business
            job.design = design
            var item = Finding(note: "Scratches on the left rear bumper.\nSuggested next step: Request a refinishing estimate.", severity: .medium, name: "Rear bumper")
            for photo in photos {
                let id = UUID()
                try photo.jpegData(compressionQuality: 0.9)?.write(to: archive.photo(id))
                item.photoIDs.append(id)
            }
            let id = UUID()
            try marked.jpegData(compressionQuality: 0.9)?.write(to: archive.photo(id))
            item.mark(item.photoIDs[1], copy: id)
            job.save(item)
            let ink = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 60)).image { _ in
                ("Sample" as NSString).draw(at: CGPoint(x: 12, y: 3), withAttributes: [
                    .font: UIFont(name: "SnellRoundhand", size: 38) ?? UIFont.italicSystemFont(ofSize: 34),
                    .foregroundColor: UIColor.black])
            }
            guard let approved = job.approvedCopy(inspector: job.inspector, ink: ink.pngData() ?? Data(), confirmed: true)
            else { throw Report.Failure.invalid }
            let url = root.appendingPathComponent("CRED-Sample.pdf")
            try Report.render(approved, draft: true, archive: archive).write(to: url, options: .atomic)
            return url
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }
}

private struct DesignReader: UIViewRepresentable {
    let document: PDFDocument
    @Binding var page: Int
    final class Coordinator: NSObject {
        var page: Binding<Int>
        init(_ page: Binding<Int>) { self.page = page }
        @objc func changed(_ note: Notification) {
            guard let view = note.object as? PDFView, let current = view.currentPage,
                  let index = view.document?.index(for: current), index != NSNotFound else { return }
            DispatchQueue.main.async { self.page.wrappedValue = index + 1 }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator($page) }
    func makeUIView(context: Context) -> PDFView {
        let reader = PDFView()
        reader.backgroundColor = .clear
        reader.displayMode = .singlePageContinuous
        reader.document = document
        reader.autoScales = true
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.changed(_:)),
                                              name: .PDFViewPageChanged, object: reader)
        return reader
    }
    func updateUIView(_ view: PDFView, context: Context) {}
    static func dismantleUIView(_ uiView: PDFView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }
}

struct DesignPreview: View {
    let design: ReportDesign
    let business: Business
    let save: () throws -> Void
    @State private var file: URL?
    @State private var document: PDFDocument?
    @State private var page = 1
    @State private var failure = ""
    var body: some View {
        VStack {
            if let document {
                DesignReader(document: document, page: $page).padding(.horizontal, 12)
                Text("\(page) of \(document.pageCount)").foregroundStyle(Color.credMuted)
            } else if failure.isEmpty { ProgressView() }
            else { Text(failure).padding() }
            Spacer(minLength: 8)
            Button {
                do { try save() } catch { failure = error.localizedDescription }
            } label: { ActionFace(label: "Save as default") }.bottomBar().disabled(document == nil)
        }
        .background(Color.credPage).navigationTitle("Report preview").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let file { ShareLink(item: file) { Image(systemName: "square.and.arrow.up") } } }
        .settingsError($failure)
        .task {
            do {
                let url = try DesignSample.preview(design, business: business)
                file = url
                guard let pdf = PDFDocument(url: url) else { throw Report.Failure.invalid }
                document = pdf
            } catch { failure = error.localizedDescription }
        }
        .onDisappear {
            if let file { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        }
    }
}
