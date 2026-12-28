import SwiftUI
import PencilKit

struct Signoff: View {
    let inspector: String
    let accept: (Data) throws -> Void
    @State private var pad = PKCanvasView()
    @State private var failure = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack {
                Text(inspector).font(.title2.bold())
                Text("Sign below to confirm your observations. Editing a finding clears this signature.")
                SignatureCanvas(pad: pad)
                    .frame(minHeight: 150, maxHeight: 280)
                    .border(.gray)
                Text(failure).foregroundStyle(.red)
                Button("Clear") { pad.drawing = PKDrawing() }
            }.padding()
            .navigationTitle("Inspector signature")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sign") {
                        let drawing = pad.drawing
                        guard !drawing.strokes.isEmpty, drawing.bounds.width > 8,
                              let image = drawing.image(from: drawing.bounds.insetBy(dx: -4, dy: -4), scale: 2).pngData()
                        else { failure = "Draw a signature first."; return }
                        do { try accept(image); dismiss() }
                        catch { failure = error.localizedDescription }
                    }
                }
            }
        }.preferredColorScheme(.light)
    }
}

private struct SignatureCanvas: UIViewRepresentable {
    let pad: PKCanvasView
    func makeUIView(context: Context) -> PKCanvasView {
        pad.drawingPolicy = .anyInput
        pad.tool = PKInkingTool(.pen, color: .black, width: 3)
        pad.backgroundColor = .white
        pad.isScrollEnabled = false
        return pad
    }
    func updateUIView(_ view: PKCanvasView, context: Context) {}
}
