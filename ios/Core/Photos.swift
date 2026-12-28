import Foundation

extension Finding {
    func displayed(_ id: UUID) -> UUID { markedCopies?[id] ?? id }

    mutating func mark(_ id: UUID, copy: UUID?) {
        guard photoIDs.contains(id) else { return }
        if markedCopies == nil { markedCopies = [:] }
        markedCopies?[id] = copy
    }

    mutating func makeCover(_ id: UUID) {
        guard let index = photoIDs.firstIndex(of: id) else { return }
        photoIDs.remove(at: index)
        photoIDs.insert(id, at: 0)
    }

    mutating func removePhoto(_ id: UUID) {
        markedCopies?[id] = nil
        photoIDs.removeAll { $0 == id }
    }

    var requiredFiles: [UUID] {
        photoIDs + photoIDs.compactMap { markedCopies?[$0] }
    }
}

struct PhotoRow: Equatable {
    let ids: [UUID]
    let height: Int

    static func layout(_ ids: [UUID]) -> [PhotoRow] {
        if ids.count == 1 { return [PhotoRow(ids: ids, height: 240)] }
        let three = ids.count == 3
        var rows = three ? [PhotoRow(ids: [ids[0]], height: 265)] : []
        for i in stride(from: three ? 1 : 0, to: ids.count, by: 2) {
            rows.append(PhotoRow(ids: Array(ids[i..<min(i + 2, ids.count)]), height: three ? 165 : 200))
        }
        return rows
    }
}
