import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Image conversions. Everything here is safe to call off the main thread.
enum ImageConverter {
    /// Cards show thumbnails at up to 320 pt, so 640 px covers Retina displays.
    static let thumbnailPixelSize = 640

    /// Downsamples without decoding the full image into memory first.
    static func thumbnail(from data: Data, maxPixelSize: Int = thumbnailPixelSize) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    static func pngAndTIFF(from data: Data) -> (png: Data, tiff: Data)? {
        guard let tiff = NSImage(data: data)?.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        return (png, tiff)
    }
}
