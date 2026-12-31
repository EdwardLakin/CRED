import SwiftUI
import PDFKit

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
                    Text(job.web?.approval == nil || job.needsSync
                         ? "Video links need a synced, signed report. Connect and finish syncing before sharing."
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
