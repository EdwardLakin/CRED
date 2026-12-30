import SwiftUI
import UIKit
import PencilKit
import ImageIO

struct PhotoEditor: View {
    @Environment(\.inspectionArchive) private var archive
    @Binding var item: Finding
    @Binding var added: [UUID]
    let camera: () -> Void
    let library: () -> Void
    @Binding var selected: UUID?
    @State private var drawing = false
    @Binding var removing: Bool
    @State private var choose = false
    @State private var expanded = false

    private var plus: some View {
        Button { choose = true } label: {
            Image(systemName: "plus").font(.title2)
                .frame(width: 70, height: 68)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.credBlue, style: StrokeStyle(lineWidth: 1, dash: [5])))
        }.accessibilityLabel("Add photo")
    }
    @ViewBuilder private func strip(_ id: UUID) -> some View {
        if item.photoIDs.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(item.photoIDs, id: \.self) { key in
                        Button { selected = key } label: {
                            Group {
                                if let thumb = photoPreview(archive, item.displayed(key), size: 190) {
                                    Image(uiImage: thumb).resizable().scaledToFill()
                                } else { Text("Missing") }
                            }.frame(width: 82, height: 68).clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(key == id ? Color.credBlue : Color.clear, lineWidth: 3))
                        }.accessibilityLabel("Photo \((item.photoIDs.firstIndex(of: key) ?? 0) + 1)")
                            .accessibilityAddTraits(key == id ? .isSelected : [])
                    }
                    plus
                }.padding(1)
            }.frame(height: 72)
        }
    }
    var body: some View {
        VStack(spacing: 12) {
            if let id = selected.flatMap({ item.photoIDs.contains($0) ? $0 : nil }) ?? item.photoIDs.first {
                let visible = item.displayed(id)
                if let photo = photoPreview(archive, visible, size: 1500) {
                    Button { expanded = true } label: {
                        Color.clear.aspectRatio(1.68, contentMode: .fit)
                            .overlay(Image(uiImage: photo).resizable().scaledToFill())
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }.accessibilityLabel("View full photo")
                        .fullScreenCover(isPresented: $expanded) {
                            ZStack(alignment: .topTrailing) {
                                Color.black.ignoresSafeArea()
                                Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: .infinity)
                                Button("Done") { expanded = false }.padding().foregroundStyle(.white)
                            }
                        }
                } else { Text("Photo missing").foregroundStyle(.red) }
                strip(id)
                AdaptiveRow(spacing: 10) {
                    Button { choose = true } label: {
                        Label(item.isForm == true ? "Add page" : "Add photo", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 46).outlined()
                    }
                    Button { drawing = true } label: {
                        Label("Markup", systemImage: "pencil.tip")
                            .frame(maxWidth: .infinity, minHeight: 46).outlined()
                    }
                }.font(.headline)
                .confirmationDialog("Remove this photo from the item?", isPresented: $removing, titleVisibility: .visible) {
                    Button("Remove photo", role: .destructive) { item.removePhoto(id); selected = nil }
                }
                .fullScreenCover(isPresented: $drawing) {
                    MarkupSheet(id: visible) { copy in
                        added.append(copy)
                        item.mark(id, copy: copy)
                    }
                }
                .onChange(of: item.photoIDs) { old, new in
                    if new.count > old.count { selected = new.last }
                }
            } else {
                Button { choose = true } label: {
                    Label(item.isForm == true ? "Scan form" : "Add photo", systemImage: "plus")
                        .frame(maxWidth: .infinity, minHeight: 50).outlined()
                }
            }
        }.foregroundStyle(Color.credBlue)
        .confirmationDialog("Add to this item", isPresented: $choose) {
            Button(item.isForm == true ? "Scan form" : "Take photo", action: camera)
            Button("Choose photos", action: library)
        }
    }
}

private struct MarkupSheet: View {
    @Environment(\.inspectionArchive) private var archive
    let id: UUID
    let apply: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pad = PKCanvasView()
    @State private var error = ""
    @State private var ink = UIColor.systemRed
    @State private var thickness = 4.0
    @State private var tool = "Pen"
    @State private var clear = false
    @State private var originalSize: CGSize?

    var body: some View {
        NavigationStack {
            if let image = photoPreview(archive, id, size: 3072) {
                VStack {
                    ZStack {
                        Image(uiImage: image).resizable()
                        InkLayer(pad: pad, ink: ink, tool: tool, thickness: thickness)
                            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                                if let old = originalSize, old.width > 0, size.width > 0 {
                                    let factor = size.width / old.width
                                    pad.drawing = pad.drawing.transformed(using: CGAffineTransform(scaleX: factor, y: factor))
                                }
                                originalSize = size
                            }
                    }.aspectRatio(image.size.width / image.size.height, contentMode: .fit)
                    Text(error).foregroundStyle(.red)
                    VStack(spacing: 10) {
                        Picker("Markup tool", selection: $tool) {
                            ForEach(["Pen", "Highlight", "Erase"], id: \.self) { Text($0) }
                        }.pickerStyle(.segmented)
                        HStack {
                            ColorPicker("Colour", selection: Binding(get: { Color(uiColor: ink) },
                                set: { ink = UIColor($0) }), supportsOpacity: false).labelsHidden()
                            Slider(value: $thickness, in: 2...16, step: 1).accessibilityLabel("Line width")
                            Text("\(Int(thickness)) pt").font(.caption.monospacedDigit())
                        }.disabled(tool == "Erase")
                        HStack {
                            Button { pad.undoManager?.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                            Button { pad.undoManager?.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }
                            Spacer()
                            Button("Clear", role: .destructive) { clear = true }
                        }.buttonStyle(.bordered)
                    }.padding(.horizontal)
                    .confirmationDialog("Clear all new marks?", isPresented: $clear) {
                        Button("Clear marks", role: .destructive) { pad.drawing = PKDrawing() }
                    }
                }
                .navigationTitle("Markup").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            guard !pad.drawing.strokes.isEmpty, pad.bounds.width > 0 else { dismiss(); return }
                            let format = UIGraphicsImageRendererFormat()
                            format.scale = 1
                            format.opaque = true
                            let data = UIGraphicsImageRenderer(size: image.size, format: format)
                                .jpegData(withCompressionQuality: 0.92) { _ in
                                    let rect = CGRect(origin: .zero, size: image.size)
                                    image.draw(in: rect)
                                    pad.drawing.image(from: pad.bounds, scale: image.size.width / pad.bounds.width).draw(in: rect)
                                }
                            do {
                                let copy = UUID()
                                try data.write(to: archive.photo(copy), options: [.atomic, .completeFileProtection])
                                apply(copy)
                                dismiss()
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                }
            } else { Button("Image unavailable · Close") { dismiss() } }
        }
    }
}

private struct InkLayer: UIViewRepresentable {
    let pad: PKCanvasView
    let ink: UIColor
    let tool: String
    let thickness: Double
    func makeUIView(context: Context) -> PKCanvasView {
        pad.backgroundColor = .clear
        pad.isOpaque = false
        pad.drawingPolicy = .anyInput
        pad.isScrollEnabled = false
        return pad
    }
    func updateUIView(_ view: PKCanvasView, context: Context) {
        switch tool {
        case "Erase": view.tool = PKEraserTool(.vector)
        case "Highlight": view.tool = PKInkingTool(.marker, color: ink, width: CGFloat(thickness) * 3)
        default: view.tool = PKInkingTool(.pen, color: ink, width: CGFloat(thickness))
        }
    }
}
