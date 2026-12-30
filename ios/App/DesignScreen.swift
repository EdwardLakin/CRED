import SwiftUI

private struct Paper: View {
    let design: ReportDesign
    let business: Business
    var compact = false
    var body: some View {
        let modern = design.theme == .modern
        let accent = Color(uiColor: design.tint)
        let navy = Color(red: 0.04, green: 0.1, blue: 0.21)
        VStack(alignment: .leading, spacing: compact ? 4 : 9) {
            HStack(spacing: 4) {
                if let bytes = business.logo, let logo = UIImage(data: bytes) {
                    Image(uiImage: logo).resizable().scaledToFit().frame(width: compact ? 10 : 30).background(.white)
                } else if business.name.trimmed.isEmpty { Image(systemName: "mountain.2.fill") }
                Text(business.name.trimmed.isEmpty ? "NORTHLINE" : business.name).bold().lineLimit(1)
                Spacer(minLength: 0)
            }.font(.system(size: compact ? 7 : 14)).padding(compact ? 4 : 8)
                .foregroundStyle(modern ? Color.white : navy)
                .background(modern ? navy : Color.white)
                .overlay(alignment: .trailing) {
                    if modern { Rectangle().fill(accent).frame(width: compact ? 7 : 23).skewEffectForDesign() }
                }.clipped()
            if design.theme != .minimal { Rectangle().fill(accent).frame(height: 2) }
            Text(design.header.trimmed.isEmpty ? "Vehicle inspection" : design.header)
                .font(.system(size: compact ? 8 : 17, weight: .bold)).lineLimit(1)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach([0.88,0.68,0.78], id: \.self) { fraction in
                        GeometryReader { geo in
                            Capsule().fill(Color.gray.opacity(0.24)).frame(width: geo.size.width * CGFloat(fraction))
                        }.frame(height: compact ? 2 : 5)
                    }
                }
                if !compact { photo.frame(width: 130, height: 54).clipped() }
            }
            if compact { photo.frame(height: 35).clipped() }
        }.foregroundStyle(navy).padding(compact ? 6 : 14).background(.white, in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.09), radius: 5, y: 3)
    }

    @ViewBuilder private var photo: some View {
        if let photo = DesignSample.photos.first {
            GeometryReader { geo in
                Image(uiImage: photo).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
            }
        }
    }
}

private extension View {
    func skewEffectForDesign() -> some View {
        transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.48, d: 1, tx: 6, ty: 0))
    }
    func selectedDesign(_ selected: Bool) -> some View {
        padding(3).overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Color.credBlue : .clear, lineWidth: 2))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct DesignScreen: View {
    @State var draft: Preferences
    let save: (Preferences) throws -> Void
    @State private var scope = "default"
    @State private var inherit = false
    private var design: Binding<ReportDesign> {
        Binding(get: { draft.design(for: scope) ?? ReportDesign() }, set: { newValue in
            inherit = false
            var all = draft.designs ?? [:]
            all[scope] = newValue
            draft.designs = all
        })
    }
    private var current: ReportDesign { design.wrappedValue }
    private var preview: some View {
        DesignPreview(design: current, business: draft.business) {
            var result = draft
            var all = result.designs ?? [:]
            if inherit { all.removeValue(forKey: scope) } else { all[scope] = current }
            result.designs = all
            try save(result)
        }
    }
    private var themes: some View {
        HStack(spacing: 8) {
            ForEach(ReportDesign.Theme.allCases, id: \.self) { theme in
                let selected = theme == current.theme
                Button { design.wrappedValue.theme = theme } label: {
                    VStack {
                        Paper(design: ReportDesign(theme: theme, accent: current.accent), business: draft.business, compact: true)
                            .selectedDesign(selected).overlay(alignment: .topTrailing) {
                                if selected {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, Color.credBlue)
                                        .font(.title3).offset(x: 3, y: -5)
                                }
                            }
                        Text(theme.rawValue).font(.subheadline.weight(.medium))
                    }
                }.accessibilityLabel(theme.rawValue)
            }
        }
    }
    private var palette: some View {
        let colors = ["#145BFF","#10203D","#008B95","#238636","#E86A13"]
        let names = ["Blue","Navy","Teal","Green","Orange"]
        return HStack {
            ForEach(colors.indices, id: \.self) { index in
                Button { design.wrappedValue.accent = colors[index] } label: {
                    Circle().fill(Color(uiColor: ReportDesign(accent: colors[index]).tint)).frame(maxWidth: 42)
                        .overlay { if current.accent == colors[index] { Image(systemName: "checkmark").bold().foregroundStyle(.white) } }
                }.accessibilityLabel(names[index])
                Spacer(minLength: 4)
            }
            ColorPicker("Custom accent", selection: Binding(get: { Color(uiColor: current.tint) }, set: { color in
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
                let rgb = [r,g,b].map { min(255, max(0, Int(($0 * 255).rounded()))) }
                design.wrappedValue.accent = String(format: "#%02X%02X%02X", rgb[0], rgb[1], rgb[2])
            }), supportsOpacity: false).labelsHidden().frame(width: 42)
        }.frame(height: 44)
    }

    private func row(_ label: String, _ symbol: String) -> some View {
        HStack {
            Image(systemName: symbol).frame(width: 28)
            Text(label).font(.headline)
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Color.credMuted)
        }.frame(minHeight: 42).contentShape(Rectangle())
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    NavigationLink { preview } label: {
                        Paper(design: current, business: draft.business)
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: "arrow.up.right.and.arrow.down.left").padding(7).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
                            }
                    }
                    Text("Report presets").font(.title2.bold())
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(ReportDesign.presets.indices, id: \.self) { index in
                                let preset = ReportDesign.presets[index]
                                Button {
                                    var value = current
                                    value.theme = preset.1.theme
                                    value.accent = preset.1.accent
                                    value.layout = preset.1.layout
                                    value.columns = preset.1.columns
                                    design.wrappedValue = value
                                } label: {
                                    VStack {
                                        Paper(design: preset.1, business: draft.business, compact: true)
                                            .frame(width: 112, height: 140).clipped()
                                        Text(preset.0).font(.caption.bold())
                                    }
                                }
                            }
                        }
                    }
                    Text("Theme").font(.title2.bold())
                    themes
                    Text("Accent color").font(.title2.bold())
                    palette
                    VStack(spacing: 2) {
                        NavigationLink { BrandingForm(draft: $draft) } label: { row("Business branding", "building.2") }
                        Divider()
                        NavigationLink { PhotoLayoutScreen(design: design) } label: { row("Photo layout", "photo.on.rectangle") }
                        Divider()
                        NavigationLink { HeaderSettings(design: design) } label: { row("Header & footer", "doc.text") }
                    }.reportCard()
                    if scope != "default" {
                        Button("Use default design") {
                            draft.designs?.removeValue(forKey: scope)
                            inherit = true
                        }.foregroundStyle(Color.credBlue)
                    }
                }.padding(16).buttonStyle(.plain)
            }
            NavigationLink { preview } label: { ActionFace(label: "Preview report") }.bottomBar()
        }.background(Color.credPage).foregroundStyle(Color.credInk)
            .navigationTitle("Report design").navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                Menu {
                    Picker("Apply to", selection: $scope) {
                        Text("All inspections").tag("default")
                        Text("General").tag("general")
                        Text("Forklift").tag("forklift")
                        ForEach(draft.templates) { template in Text(template.name).tag(template.id.uuidString.lowercased()) }
                    }
                } label: { Image(systemName: "square.3.layers.3d") }.accessibilityLabel("Apply to template")
            }
            .onChange(of: scope) { _, _ in inherit = false }
    }
}

private struct HeaderSettings: View {
    @Binding var design: ReportDesign
    var body: some View {
        Form {
            Section("Header") { TextField("Report heading", text: $design.header) }
            Section("Footer") {
                TextField("Footer text", text: $design.footer)
                Toggle("Page numbers", isOn: $design.pageNumbers)
            }
            Picker("Signature position", selection: $design.signatureLeft) {
                Text("Left").tag(true)
                Text("Right").tag(false)
            }
        }.navigationTitle("Header & footer")
            .onChange(of: design.header) { _, text in design.header = String(text.prefix(60)) }
            .onChange(of: design.footer) { _, text in design.footer = String(text.prefix(60)) }
    }
}

private struct PhotoLayoutScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var design: ReportDesign

    private var sample: some View {
        let ids = DesignSample.photos.map { _ in UUID() }
        let rows = design.rows(Finding(photoIDs: ids))
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(rows.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    ForEach(rows[index].ids, id: \.self) { id in
                        if let position = ids.firstIndex(of: id) {
                            let photo = DesignSample.photos[position]
                            let displayed = position == 1 && design.markup ? DesignSample.marked ?? photo : photo
                            GeometryReader { geo in
                                Image(uiImage: displayed).resizable().scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                }.frame(height: rows.count == 3 ? 84 : (index == 0 ? 132 : 100))
            }
            Text("Scratches on the left rear bumper.").font(.subheadline)
        }.reportCard()
    }

    private func diagram(_ style: ReportDesign.Layout) -> some View {
        let rows = style == .featured ? [1,2] : (style == .grid ? [2,2] : [1,1,1])
        return VStack(spacing: 5) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(0..<rows[row], id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.61, green: 0.70, blue: 0.84))
                    }
                }
            }
        }.frame(height: 56)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Multiple photos").font(.title2.bold())
                    sample
                    HStack(spacing: 8) {
                        ForEach(ReportDesign.Layout.allCases, id: \.self) { style in
                            Button { design.layout = style } label: {
                                VStack {
                                    diagram(style)
                                    Text(style.rawValue).font(.subheadline.weight(.medium))
                                }.reportCard().selectedDesign(style == design.layout)
                            }.buttonStyle(.plain)
                        }
                    }
                    VStack {
                        HStack {
                            Text("Single photo")
                            Spacer()
                            Picker("Single photo", selection: $design.fullWidth) {
                                Text("Full width").tag(true)
                                Text("Beside note").tag(false)
                            }.labelsHidden().tint(Color.credMuted)
                        }.frame(minHeight: 40)
                        Divider()
                        Stepper("Photos per row   \(design.layout == .stacked ? 1 : design.columns)", value: $design.columns, in: 1...3)
                            .disabled(design.layout == .stacked)
                        Divider()
                        Toggle("Show timestamps", isOn: $design.timestamps)
                        Divider()
                        Toggle("Include markup", isOn: $design.markup)
                    }.font(.headline).tint(.green).reportCard()
                }.padding(16)
            }
            Button { dismiss() } label: { ActionFace(label: "Done") }.bottomBar()
        }.background(Color.credPage).foregroundStyle(Color.credInk)
            .navigationTitle("Photo layout").navigationBarTitleDisplayMode(.inline)
    }
}
