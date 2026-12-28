import SwiftUI
import PencilKit
import PDFKit

struct ApproveScreen: View {
    @Environment(\.inspectionArchive) private var archive
    let job: Inspection
    let savedSignature: Data?
    let finish: (Inspection) throws -> Void
    @State private var pad = PKCanvasView()
    @State private var name = ""
    @State private var confirmed = false
    @State private var preview: PDFDocument?
    @State private var failure = ""
    @FocusState private var editingName: Bool

    init(job: Inspection, savedSignature: Data?, finish: @escaping (Inspection) throws -> Void) {
        self.job = job
        self.savedSignature = savedSignature
        self.finish = finish
        _name = State(initialValue: job.inspector)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ReportHeading(stage: .approve, job: job)
                    AdaptiveRow {
                        Image(systemName: "doc.text").foregroundStyle(Color.credBlue).font(.title2)
                        Divider()
                        Text(job.itemSummary).font(.subheadline)
                        Spacer()
                        Button {
                            do {
                                try archive.checkFiles(job)
                                let draft = job.approvalDraft(inspector: name)
                                let data = try Report.render(draft, draft: true, archive: archive)
                                guard let document = PDFDocument(data: data) else { throw Report.Failure.missing }
                                preview = document
                            } catch { failure = error.localizedDescription }
                        } label: {
                            Label("Preview report", systemImage: "eye").foregroundStyle(Color.credBlue)
                                .font(.subheadline.weight(.medium))
                        }
                    }.reportCard()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Inspector").font(.title3.bold())
                        HStack {
                            TextField("Inspector name", text: $name).focused($editingName)
                                .textContentType(.name).submitLabel(.done)
                            Button { editingName = true } label: {
                                Image(systemName: "pencil").foregroundStyle(Color.credBlue).font(.title2)
                            }.accessibilityLabel("Edit inspector")
                        }.reportCard()
                    }
                    VStack(spacing: 8) {
                        AdaptiveRow {
                            Text("Signature").font(.title3.bold())
                            Spacer()
                            if let savedSignature, let drawing = try? PKDrawing(data: savedSignature) {
                                Button("Use saved") { pad.drawing = drawing; confirmed = false }.foregroundStyle(Color.credBlue)
                            }
                            Button("Clear") { pad.drawing = PKDrawing(); confirmed = false }
                                .foregroundStyle(Color.credBlue)
                        }
                        if archive.directory != deviceArchive.directory {
                            Text("Approval syncs this signature and signed PDF to your workspace. Your reusable signature stays on this device.").font(.footnote)
                        }
                        SignatureCanvas(pad: pad, changed: { confirmed = false }).frame(height: 166)
                            .overlay(alignment: .bottom) {
                                Divider().padding(.horizontal, 16).padding(.bottom, 22).allowsHitTesting(false)
                            }.clipShape(RoundedRectangle(cornerRadius: 12)).outlined()
                            .accessibilityLabel("Draw your signature")
                    }
                    Button {
                        editingName = false
                        confirmed.toggle()
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: confirmed ? "checkmark.square.fill" : "square")
                                .font(.title2).foregroundStyle(Color.credBlue)
                            Text("I’ve reviewed this report and approve it for export.")
                                .multilineTextAlignment(.leading)
                        }
                    }.accessibilityValue(confirmed ? "Checked" : "Unchecked")
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }.scrollDismissesKeyboard(.interactively)
            Button(action: approve) { ActionFace(label: "Approve report", icon: "checkmark") }
                .disabled(!confirmed).opacity(confirmed ? 1 : 0.45).bottomBar()
        }
            .onChange(of: name) { _, _ in confirmed = false }
            .reportPreview($preview)
            .alert("Report", isPresented: Binding(get: { !failure.isEmpty }, set: { if !$0 { failure = "" } })) {
                Button("OK") { failure = "" }
            } message: { Text(failure) }
    }

    private func approve() {
        let drawing = pad.drawing
        guard !drawing.strokes.isEmpty, drawing.bounds.width > 8,
              let ink = Report.signatureInk(drawing.image(from: drawing.bounds.insetBy(dx: -4, dy: -4), scale: 2)).pngData()
        else { failure = "Draw your signature before approving."; return }
        guard let approved = job.approvedCopy(inspector: name, ink: ink, confirmed: confirmed)
        else { failure = "Enter the inspector’s name and confirm approval."; return }
        do { try finish(approved) }
        catch { failure = error.localizedDescription }
    }
}

struct SignatureCanvas: UIViewRepresentable {
    let pad: PKCanvasView
    var changed: () -> Void = {}
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let changed: () -> Void
        init(_ changed: @escaping () -> Void) { self.changed = changed }
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { changed() }
    }
    func makeCoordinator() -> Coordinator { Coordinator(changed) }
    func makeUIView(context: Context) -> PKCanvasView {
        pad.delegate = context.coordinator
        pad.overrideUserInterfaceStyle = .light
        pad.drawingPolicy = .anyInput
        pad.tool = PKInkingTool(.pen, color: .black, width: 3)
        pad.backgroundColor = .white
        pad.isScrollEnabled = false
        return pad
    }
    func updateUIView(_ view: PKCanvasView, context: Context) {}
}
