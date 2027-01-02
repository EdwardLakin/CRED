import SwiftUI
import PDFKit
import MessageUI
import UniformTypeIdentifiers

// Present the system composer only after attaching the exact approved file.
private struct Delivery: Identifiable {
    let id = UUID()
    let controller: UIViewController
}

private struct Composer: UIViewControllerRepresentable {
    let delivery: Delivery
    let finish: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = delivery.controller
        (controller as? MFMailComposeViewController)?.mailComposeDelegate = context.coordinator
        (controller as? MFMessageComposeViewController)?.messageComposeDelegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate, MFMessageComposeViewControllerDelegate {
        let finish: (Bool) -> Void
        init(_ finish: @escaping (Bool) -> Void) { self.finish = finish }
        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            finish(result == .failed || error != nil)
        }
        func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                          didFinishWith result: MessageComposeResult) {
            finish(result == .failed)
        }
    }
}

private struct DeliveryActions: View {
    let file: URL
    let title: String
    @State private var delivery: Delivery?
    @State private var problem: String?
    @State private var preparing = false

    private func compose(mail: Bool) {
        guard delivery == nil, !preparing else { return }
        if mail {
            guard MFMailComposeViewController.canSendMail() else {
                problem = "Mail is not configured. Use Share PDF to choose another email app."
                return
            }
        } else {
            guard MFMessageComposeViewController.canSendText(),
                  MFMessageComposeViewController.canSendAttachments(),
                  MFMessageComposeViewController.isSupportedAttachmentUTI(UTType.pdf.identifier) else {
                problem = "Messages cannot attach a PDF on this device. Try Email or Share PDF."
                return
            }
        }
        preparing = true
        let source = file
        Task { @MainActor in
            defer { preparing = false }
            let bytes = await Task.detached(priority: .userInitiated) {
                try? Data(contentsOf: source, options: .mappedIfSafe)
            }.value
            guard let bytes, !bytes.isEmpty else {
                problem = "Could not read the approved PDF. Reopen the report and try again."
                return
            }
            if mail {
                let editor = MFMailComposeViewController()
                editor.setSubject("Inspection report — " + title)
                editor.setMessageBody("The inspection report is attached.", isHTML: false)
                editor.addAttachmentData(bytes, mimeType: "application/pdf", fileName: source.lastPathComponent)
                delivery = Delivery(controller: editor)
            } else {
                let editor = MFMessageComposeViewController()
                guard editor.addAttachmentData(bytes, typeIdentifier: UTType.pdf.identifier,
                                               filename: source.lastPathComponent) else {
                    problem = "Messages could not attach this PDF. Try Email or Share PDF."
                    return
                }
                delivery = Delivery(controller: editor)
            }
        }
    }

    var body: some View {
        AdaptiveRow(spacing: 12) {
            Button { compose(mail: false) } label: {
                Label("Text PDF", systemImage: "message.fill").frame(maxWidth: .infinity).reportCard()
            }
            Button { compose(mail: true) } label: {
                Label("Email PDF", systemImage: "envelope.fill").frame(maxWidth: .infinity).reportCard()
            }
        }
        .font(.headline).foregroundStyle(Color.credBlue).disabled(preparing)
        .sheet(item: $delivery) { selection in
            Composer(delivery: selection) { failed in
                delivery = nil
                if failed { problem = "The PDF could not be sent. Try again or use Share PDF." }
            }.ignoresSafeArea()
        }
        .alert("Sharing unavailable", isPresented: Binding(get: { problem != nil },
            set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }
}

private struct ReportReader: UIViewRepresentable {
    let document: PDFDocument
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = document
        view.autoScales = true
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}

extension View {
    func reportPreview(_ document: Binding<PDFDocument?>) -> some View {
        sheet(isPresented: Binding(get: { document.wrappedValue != nil },
                                   set: { if !$0 { document.wrappedValue = nil } })) {
            NavigationStack {
                if let pdf = document.wrappedValue {
                    ReportReader(document: pdf).navigationTitle("Report preview")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { document.wrappedValue = nil }
                            }
                        }
                }
            }
        }
    }
}

private struct SaveReport: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

struct ExportScreen: View {
    @Environment(\.inspectionArchive) private var archive
    let job: Inspection
    let file: URL
    let syncMessage: String
    let edit: () -> Void
    @State private var document: PDFDocument?
    @State private var thumbnail: UIImage?
    @State private var preview: PDFDocument?
    @State private var saving = false
    @State private var loaded = false
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ReportHeading(stage: .export, job: job)
                if job.findings.contains(where: { !$0.clips.isEmpty }) {
                    Text(!job.canShareReport
                         ? "Video links are not active yet. Sharing unlocks when this signed report and its videos finish syncing. You can still preview or save the PDF."
                         : "Anyone with a video link or QR code can play that clip.")
                        .font(.footnote).foregroundStyle(Color.credMuted)
                }
                if archive.directory != deviceArchive.directory, job.signature?.copyID != nil {
                    SaveStateLabel(state: SaveState(job: job, connected: true, problem: !syncMessage.isEmpty))
                        .font(.footnote)
                    if !syncMessage.isEmpty { Text(syncMessage).font(.footnote).foregroundStyle(Color.credMuted) }
                }
                Button(action: edit) {
                    Label("Edit report", systemImage: "pencil").font(.headline).foregroundStyle(Color.credBlue)
                }
                if document != nil && job.canShareReport { DeliveryActions(file: file, title: job.reportTitle).id(file) }
                if let thumbnail {
                    if let document {
                        Text(document.pageCount == 1 ? "1 page" : "\(document.pageCount) pages")
                            .font(.subheadline).foregroundStyle(Color.credMuted)
                    }
                    Button { preview = document } label: {
                        Image(uiImage: thumbnail).resizable().scaledToFit().frame(maxHeight: 330)
                            .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                    }.accessibilityLabel("Preview PDF")
                    Button { preview = document } label: {
                        Label("Preview PDF", systemImage: "eye").font(.headline).foregroundStyle(Color.credBlue)
                    }
                    Button { saving = true } label: {
                        HStack {
                            Image(systemName: "folder").foregroundStyle(Color.credBlue).font(.title3)
                            Text("Save to Files").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.reportCard()
                    }
                } else if document == nil && !loaded {
                    ProgressView("Opening PDF…")
                } else {
                    Text("Could not open the PDF. Return to Review and try again.").foregroundStyle(.red)
                }
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }.onAppear {
            document = PDFDocument(url: file)
            loaded = true
            thumbnail = document?.page(at: 0)?.thumbnail(of: CGSize(width: 612, height: 792), for: .mediaBox)
        }.reportPreview($preview)
            .sheet(isPresented: $saving) { SaveReport(file: file) }
    }
}
