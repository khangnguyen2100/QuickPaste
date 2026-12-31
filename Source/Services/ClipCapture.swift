import CryptoKit
import Foundation

/// A clipboard change read from the pasteboard, ready to be stored as a `ClipboardItem`.
struct ClipCapture: Sendable {
    let content: ContentTypeClassifier.ClassifiedContent
    let contentHash: String
    let thumbnailData: Data?
    let sourceAppName: String?
    let sourceAppBundleId: String?
    let capturedAt: Date

    /// Hashes the content and renders the thumbnail. Slow for large images, so call it off the main thread.
    init(
        content: ContentTypeClassifier.ClassifiedContent,
        sourceAppName: String? = nil,
        sourceAppBundleId: String? = nil,
        capturedAt: Date = Date()
    ) {
        self.content = content
        self.sourceAppName = sourceAppName
        self.sourceAppBundleId = sourceAppBundleId
        self.capturedAt = capturedAt
        contentHash = SHA256.hash(data: content.rawData).map { String(format: "%02x", $0) }.joined()
        thumbnailData = content.contentType == .image ? ImageConverter.thumbnail(from: content.rawData) : nil
    }
}
