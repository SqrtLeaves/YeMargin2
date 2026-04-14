import Foundation
import PDFKit
import AppKit

final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private init() {}

    private var cache: [String: NSImage] = [:]
    private let lock = NSLock()

    func thumbnail(for url: URL, size: NSSize) -> NSImage? {
        let key = "\(url.path)_\(size.width)_\(size.height)"

        lock.lock()
        if let cached = cache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let pdf = PDFDocument(url: url),
              let page = pdf.page(at: 0) else {
            return nil
        }

        let image = page.thumbnail(of: size, for: .cropBox)

        lock.lock()
        cache[key] = image
        lock.unlock()

        return image
    }

    func clear() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }
}
