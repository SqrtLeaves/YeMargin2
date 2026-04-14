import Foundation
import SwiftData
import PDFKit

@Model
class PDFDocumentRecord {
    @Attribute(.unique) var id: UUID
    var filename: String
    var title: String
    var pageCount: Int
    var addedAt: Date
    var relativePath: String

    var vault: Vault?
    var folder: Folder?
    var categories: [Category]? = []
    var lastOpenedAt: Date?
    var isInTrash: Bool = false

    @Relationship(deleteRule: .cascade, inverse: \DocumentAnnotation.document)
    var annotations: [DocumentAnnotation]? = []

    init(filename: String, title: String, pageCount: Int, relativePath: String, vault: Vault, folder: Folder? = nil) {
        self.id = UUID()
        self.filename = filename
        self.title = title
        self.pageCount = pageCount
        self.addedAt = Date()
        self.relativePath = relativePath
        self.vault = vault
        self.folder = folder
    }

    var fileURL: URL? {
        guard let vault = vault else { return nil }
        return vault.url.appendingPathComponent(relativePath)
    }

    func loadPDFDocument() -> PDFDocument? {
        guard let url = fileURL else { return nil }
        return PDFDocument(url: url)
    }
}
