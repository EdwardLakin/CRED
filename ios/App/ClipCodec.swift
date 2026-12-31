import AVFoundation
import UIKit

enum ClipCodec {
    enum Failure: LocalizedError {
        case length, format, size
        var errorDescription: String? {
            switch self {
            case .length: return "Choose a video up to 60 seconds long. Trim longer clips in Photos first."
            case .format: return "Could not read this video. Try a different clip."
            case .size: return "The compressed clip is too large. Try a shorter recording."
            }
        }
    }

    static func validate(_ asset: AVURLAsset) async throws {
        let duration = try await asset.load(.duration)
        guard VideoClip.accepts(duration.seconds) else { throw Failure.length }
        guard !(try await asset.loadTracks(withMediaType: .video)).isEmpty else { throw Failure.format }
    }

    static func poster(_ id: UUID, _ archive: Archive) async throws {
        let asset = AVURLAsset(url: archive.movie(id))
        try await validate(asset)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 800, height: 800)
        let frame = try await generator.image(at: .zero)
        guard let jpg = UIImage(cgImage: frame.image).jpegData(compressionQuality: 0.83) else { throw Failure.format }
        try jpg.write(to: archive.poster(id), options: [.atomic, .completeFileProtection])
    }

    static func compress(_ source: URL, into archive: Archive) async throws -> VideoClip {
        let asset = AVURLAsset(url: source)
        try await validate(asset)
        let clip = VideoClip()
        let target = archive.movie(clip.id)
        try FileManager.default.createDirectory(at: archive.directory, withIntermediateDirectories: true)
        do {
            guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality)
            else { throw Failure.format }
            export.shouldOptimizeForNetworkUse = true
            export.metadataItemFilter = AVMetadataItemFilter.forSharing()
            try await export.export(to: target, as: .mp4)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: target.path)
            let size = try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0 && size <= VideoClip.maxBytes else { throw Failure.size }
            try await poster(clip.id, archive)
            return clip
        } catch {
            archive.eraseClip(clip.id)
            throw error
        }
    }
}
