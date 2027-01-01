import SwiftUI

extension View {
    func reportCard() -> some View {
        padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.credSurface, in: RoundedRectangle(cornerRadius: 12)).outlined()
    }
}

struct ReportHeading: View {
    let stage: ReportStage
    let job: Inspection
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(stage.rawValue).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(job.reportTitle).font(.title2.weight(.medium))
            if stage == .review { Text(job.itemSummary).font(.subheadline) }
            if stage == .export {
                Label("Approved", systemImage: "checkmark.circle.fill").font(.headline)
                    .foregroundStyle(Color.credSuccess)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ReviewScreen: View {
    @Environment(\.inspectionArchive) private var archive
    let job: Inspection
    let edit: (Finding) -> Void
    let add: () -> Void
    let commit: (Inspection) throws -> Void
    @State private var ordering = false
    @State private var errorText = ""

    var body: some View {
        List {
            Group {
                ReportHeading(stage: .review, job: job)
                HStack {
                    Text("Items").font(.title3.bold())
                    Spacer()
                    if job.findings.count > 1 {
                        Button {
                            ordering.toggle()
                        } label: {
                            Label(ordering ? "Done" : "Reorder", systemImage: ordering ? "checkmark" : "arrow.up.arrow.down")
                                .foregroundStyle(Color.credBlue).frame(minHeight: 44)
                        }
                    }
                }
                if !job.missing.isEmpty {
                    Text("Complete the remaining checks in Capture before approval.").foregroundStyle(Color.credMuted)
                }
                if !errorText.isEmpty { Text(errorText).foregroundStyle(.red) }
            }.listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 0, trailing: 20))
            ForEach(job.findings) { item in
                Button { edit(item) } label: {
                    AdaptiveRow {
                        if let id = item.photoIDs.first, let photo = photoPreview(archive, item.displayed(id), size: 260) {
                            Image(uiImage: photo).resizable().scaledToFill()
                                .frame(width: 84, height: 76).clipShape(RoundedRectangle(cornerRadius: 8))
                        } else if let clip = item.clips.first, let image = UIImage(contentsOfFile: archive.poster(clip.id).path) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 84, height: 76)
                                .clipShape(RoundedRectangle(cornerRadius: 8)).overlay(Image(systemName: "play.circle.fill").foregroundStyle(.white))
                        } else {
                            Image(systemName: item.photoIDs.isEmpty ? "note.text" : "photo.badge.exclamationmark")
                                .frame(width: 84, height: 76).background(Color.credBlue.opacity(0.06))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.displayTitle).font(.headline).lineLimit(2)
                            if !item.note.isEmpty && item.note != item.displayTitle {
                                Text(item.note).font(.subheadline).lineLimit(2)
                            }
                            if let rating = item.severity { Text(rating.rawValue.capitalized).font(.caption.bold()) }
                            Label(item.countLabel, systemImage: item.photoIDs.isEmpty ? "note.text" : "square.on.square")
                                .font(.footnote).foregroundStyle(Color.credMuted)
                        }
                        Spacer(minLength: 0)
                        if !ordering { Image(systemName: "chevron.right").font(.subheadline.bold()) }
                    }.reportCard().contentShape(Rectangle())
                }.disabled(ordering)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            }.onMove { offsets, destination in
                var next = job
                var items = job.findings
                items.move(fromOffsets: offsets, toOffset: destination)
                next.reorder(items)
                do { try commit(next); errorText = "" }
                catch { errorText = error.localizedDescription }
            }
            Button(action: add) {
                HStack {
                    Image(systemName: "plus.circle.fill").foregroundStyle(Color.credBlue).font(.title2)
                    Text("Add item").font(.headline)
                }.reportCard()
            }.disabled(ordering).listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        }.listStyle(.plain).scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(ordering ? .active : .inactive))
    }
}
