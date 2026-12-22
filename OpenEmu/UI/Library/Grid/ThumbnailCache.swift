import AppKit
import ImageIO

/// Decodes and caches downsized covers and screenshots.
final class ThumbnailCache {
    
    static let shared = ThumbnailCache()
    
    private let cache = NSCache<NSString, NSImage>()
    
    init() {
        cache.totalCostLimit = 256 << 20
    }
    
    /// The decoded sizes to choose from, so zooming doesn't decode at every step.
    static func pixelSize(for points: CGFloat, scale: CGFloat) -> Int {
        let pixels = points * scale
        return pixels <= 320 ? 320 : pixels <= 640 ? 640 : 1024
    }
    
    private func key(_ url: URL, _ size: Int) -> NSString {
        "\(size) \(url.absoluteString)" as NSString
    }
    
    func cached(_ url: URL, pixelSize: Int) -> NSImage? {
        cache.object(forKey: key(url, pixelSize))
    }
    
    /// Returns nil if the file is missing or isn't an image.
    @concurrent
    func image(at url: URL, pixelSize: Int) async -> NSImage? {
        if let image = cached(url, pixelSize: pixelSize) { return image }
        guard !Task.isCancelled else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixelSize,
        ] as [CFString: Any]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        let image = NSImage(cgImage: thumbnail, size: .zero)
        cache.setObject(image, forKey: key(url, pixelSize), cost: thumbnail.bytesPerRow * thumbnail.height)
        return image
    }
}
