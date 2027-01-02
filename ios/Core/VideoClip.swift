import Foundation

struct VideoClip: Codable, Identifiable, Equatable {
    var id = UUID()
    var key = UUID()
    static let limit = 60.0
    static let maxBytes = 48 * 1024 * 1024
    static func accepts(_ duration: Double) -> Bool { duration > 0 && duration <= limit }

    var playback: URL {
        URL(string: "\(CredSite.origin.absoluteString)/api/watch#\(id.uuidString.lowercased())/\(key.uuidString.lowercased())")!
    }
}

extension Finding {
    var clips: [VideoClip] {
        get { videos ?? [] }
        set { videos = newValue.isEmpty ? nil : newValue }
    }
}

extension Archive {
    func movie(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".mp4") }
    func poster(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + "-preview.jpg") }
    func eraseClip(_ id: UUID) {
        for url in [movie(id), poster(id)] { try? FileManager.default.removeItem(at: url) }
    }
}
