import SwiftUI
import UIKit
import PencilKit
import ImageIO

private func preview(_ id: UUID, size: Int) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(archive.photo(id) as CFURL, nil),
          let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size
          ] as CFDictionary) else { return nil }
    return UIImage(cgImage: thumb)
}

struct PhotoEditor: View {
    @Binding var item: Finding
    @Binding var added: [UUID]
    @State private var selected: UUID?
    @State private var drawing = false
    @State private var removing = false

    var body: some View {
        if let id = selected.flatMap({ item.photoIDs.contains($0) ? $0 : nil }) ?? item.photoIDs.first {
            let visible = item.displayed(id)
            if let photo = preview(visible, size: 1200) {
                Image(uiImage: photo).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 260)
                    .accessibilityLabel("Item photo")
            } else { Text("Photo missing").foregroundStyle(.red) }
            if item.photoIDs.count > 1 {
                ScrollView(.horizontal) {
                    LazyHStack {
                        ForEach(item.photoIDs, id: \.self) { key in
                            Button { selected = key } label: {
                                if let thumb = preview(item.displayed(key), size: 160) {
                                    Image(uiImage: thumb).resizable().scaledToFill().frame(width: 66, height: 66)
                                        .clipped().overlay(Rectangle().stroke(key == id ? Color.accentColor : .clear, lineWidth: 4))
                                } else { Text("Missing") }
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            HStack {
                Button("Markup", systemImage: "pencil.tip") { drawing = true }
                Spacer()
                Menu {
                    if id != item.photoIDs.first {
                        Button("Make first photo") { item.makeCover(id) }
                    }
                    if visible != id { Button("Restore original") { item.mark(id, copy: nil) } }
                    Button("Remove photo", role: .destructive) { removing = true }
                } label: { Image(systemName: "ellipsis.circle").frame(width: 44, height: 44) }
                .accessibilityLabel("Photo options")
            }.buttonStyle(.borderless)
            .confirmationDialog("Remove this photo from the item?", isPresented: $removing, titleVisibility: .visible) {
                Button("Remove photo", role: .destructive) { item.removePhoto(id); selected = nil }
            }
            .fullScreenCover(isPresented: $drawing) {
                MarkupSheet(id: visible) { copy in
                    added.append(copy)
                    item.mark(id, copy: copy)
                }
            }
        }
    }
}

private struct MarkupSheet: View {
    let id: UUID
    let apply: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pad = PKCanvasView()
    @State private var error = ""
    @State private var ink = UIColor.systemRed
    @State private var originalSize: CGSize?

    var body: some View {
        NavigationStack {
            if let image = preview(id, size: 3072) {
                VStack {
                    ZStack {
                        Image(uiImage: image).resizable()
                        InkLayer(pad: pad, ink: ink)
                            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                                if let old = originalSize, old.width > 0, size.width > 0 {
                                    let factor = size.width / old.width
                                    pad.drawing = pad.drawing.transformed(using: CGAffineTransform(scaleX: factor, y: factor))
                                }
                                originalSize = size
                            }
                    }.aspectRatio(image.size.width / image.size.height, contentMode: .fit)
                    Text(error).foregroundStyle(.red)
                    HStack {
                        Button("Red") { ink = .systemRed }
                        Button("Yellow") { ink = .systemYellow }
                        Button("Undo") { pad.undoManager?.undo() }
                        Button("Clear") { pad.drawing = PKDrawing() }
                    }.buttonStyle(.bordered)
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
    func makeUIView(context: Context) -> PKCanvasView {
        pad.backgroundColor = .clear
        pad.isOpaque = false
        pad.drawingPolicy = .anyInput
        pad.isScrollEnabled = false
        return pad
    }
    func updateUIView(_ view: PKCanvasView, context: Context) {
        view.tool = PKInkingTool(.pen, color: ink, width: 4)
    }
}
