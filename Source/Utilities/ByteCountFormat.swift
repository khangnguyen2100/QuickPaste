import Foundation

enum ByteCountFormat {
    static func string(_ bytes: Int) -> String {
        let kilobytes = Double(bytes) / 1024
        return kilobytes >= 1024
            ? String(format: "%.1f MB", kilobytes / 1024)
            : "\(Int(kilobytes)) KB"
    }
}
