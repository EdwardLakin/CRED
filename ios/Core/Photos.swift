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
