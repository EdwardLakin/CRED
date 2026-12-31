import SwiftUI
import VisionKit

enum Launch { case video, videos, note, library, camera, scan, edit }

extension Appearance {
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

extension Color {
    static let credBlue = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.32, green: 0.61, blue: 1, alpha: 1)
            : UIColor(red: 0.035, green: 0.31, blue: 0.98, alpha: 1)
    })
    static let credInk = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .white : UIColor(red: 0.045, green: 0.105, blue: 0.19, alpha: 1)
    })
    static let credLine = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGray3 : UIColor(red: 0.82, green: 0.86, blue: 0.91, alpha: 1)
    })
    static let credMuted = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .lightGray : UIColor(red: 0.34, green: 0.40, blue: 0.50, alpha: 1)
    })
    static let credSurface = Color(uiColor: .secondarySystemGroupedBackground)
    static let credPage = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGroupedBackground : UIColor(red: 0.94, green: 0.955, blue: 0.98, alpha: 1)
    })
}

struct CredHeader<Options: View>: View {
    let stage: ReportStage
    let back: () -> Void
    @ViewBuilder var options: () -> Options
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                CredWordmark(height: 29)
                HStack {
                    Button(action: back) { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                        .accessibilityLabel("Back")
                    Spacer()
                    Menu(content: options) {
                        Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                    }.accessibilityLabel("More options")
                }.font(.title3.bold()).foregroundStyle(Color.credBlue)
            }.padding(.horizontal, 6)
            HStack(alignment: .top, spacing: 0) {
                ForEach(ReportStage.allCases, id: \.self) { step in
                    let current = stage == step
                    let done = step.position < stage.position
                    VStack(spacing: 5) {
                        ZStack {
                            HStack(spacing: 0) {
                                Rectangle().fill(step == .capture ? Color.clear : (done || current ? Color.credBlue : Color.credLine))
                                Rectangle().fill(step == .export ? Color.clear : (done ? Color.credBlue : Color.credLine))
                            }.frame(height: 1.5)
                            Circle().fill(current || done ? Color.credBlue : Color.credSurface)
                                .overlay(Circle().stroke(current || done ? Color.clear : Color.credLine, lineWidth: 1.5))
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Color.credBlue.opacity(current ? 0.12 : 0)).padding(-5))
                            Group {
                                if done { Image(systemName: "checkmark") }
                                else { Text("\(step.position + 1)") }
                            }.font(.subheadline.bold())
                                .foregroundStyle(current || done ? Color.white : Color.credMuted)
                        }
                        Text(step.rawValue).font(.footnote.weight(current ? .bold : .medium))
                            .foregroundStyle(current ? Color.credInk : Color.credMuted)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }.frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(current ? .isSelected : [])
                }
            }
        }.foregroundStyle(Color.credInk).padding(.bottom, 10).background(Color.credSurface)
    }
}

struct ActionFace: View {
    let label: String
    var icon: String? = nil
    var forward = false
    var body: some View {
        HStack {
            if let icon { Image(systemName: icon) }
            Text(label)
        }.font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50)
            .background(Color(red: 0.035, green: 0.31, blue: 0.98), in: RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .trailing) {
                if forward { Image(systemName: "arrow.right").foregroundStyle(.white).padding(.trailing, 15) }
            }
    }
}

extension View {
    func outlined(_ radius: CGFloat = 12) -> some View {
        overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.credLine, lineWidth: 1))
    }
    func bottomBar() -> some View {
        padding(.horizontal, 20).padding(.vertical, 8).background(Color.credSurface)
    }
}

struct CaptureTile: View {
    let title: String
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 23, weight: .medium)).foregroundStyle(Color.credBlue)
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity, minHeight: 78).contentShape(Rectangle()).outlined()
        }
    }
}

struct DocumentScanner: UIViewControllerRepresentable {
    let result: (VNDocumentCameraScan?, String?) -> Void
    func makeCoordinator() -> Delegate { Delegate(result) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }
    func updateUIViewController(_ view: VNDocumentCameraViewController, context: Context) {}
    final class Delegate: NSObject, VNDocumentCameraViewControllerDelegate {
        let result: (VNDocumentCameraScan?, String?) -> Void
        init(_ result: @escaping (VNDocumentCameraScan?, String?) -> Void) { self.result = result }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { result(nil, nil) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            result(nil, error.localizedDescription)
        }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            result(scan, nil)
        }
    }
}

extension Color {
    static let credSuccess = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGreen : UIColor(red: 0, green: 0.43, blue: 0.24, alpha: 1)
    })
}

// Preserve the horizontal layout at regular sizes and let labels wrap on larger type.
struct AdaptiveRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content
    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(spacing: spacing))
        layout { content() }
    }
}

struct SaveStateLabel: View {
    let state: SaveState
    var body: some View {
        Label(state.text, systemImage: state.icon)
            .foregroundStyle(state == .attention ? Color.primary :
                                state == .pending || state == .local || state == .revision ? Color.credMuted : Color.credSuccess)
    }
}

struct CredWordmark: View {
    var height: CGFloat = 32
    var body: some View {
        Image("CredWordmark").resizable().scaledToFit()
            .frame(width: height * 388 / 120, height: height)
            .accessibilityLabel("CRED")
    }
}
