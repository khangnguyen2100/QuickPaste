import AppKit

@MainActor
enum ThumbnailImageCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 180
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()

    static func image(for item: ClipboardItem) -> NSImage? {
        let key = item.id.uuidString as NSString
        if let cached = cache.object(forKey: key) { return cached }

        guard let image = NSImage(data: item.thumbnailData ?? item.rawData) else { return nil }
        // Decoded size, not the compressed file size, is what the image takes up in memory.
        let pixels = image.representations.first.map { $0.pixelsWide * $0.pixelsHigh } ?? 0
        cache.setObject(image, forKey: key, cost: pixels * 4)
        return image
    }
}
