import UIKit
import ImageIO

func photoPreview(_ archive: Archive, _ id: UUID, size: Int) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(archive.photo(id) as CFURL, nil),
          let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size
          ] as CFDictionary) else { return nil }
    return UIImage(cgImage: thumb)
}

// Decode large camera-roll assets at the retained evidence size before JPEG encoding.
func importImage(_ data: Data, form: Bool) -> UIImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: form ? 4096 : 3072
          ] as CFDictionary) else { return nil }
    return UIImage(cgImage: thumb)
}
