import Foundation
import SwiftData

@Model
class Folder {
    @Attribute(.unique) var id: UUID
    var name: String
    var relativePath: String
    var createdAt: Date

    var vault: Vault?
    var parent: Folder?

    @Relationship(deleteRule: .cascade, inverse: \Folder.parent)
    var children: [Folder]? = []

    @Relationship(deleteRule: .nullify, inverse: \PDFDocumentRecord.folder)
    var documents: [PDFDocumentRecord]? = []

    init(name: String, relativePath: String, vault: Vault, parent: Folder? = nil) {
        self.id = UUID()
        self.name = name
        self.relativePath = relativePath
        self.createdAt = Date()
        self.vault = vault
        self.parent = parent
    }

    var url: URL? {
        guard let vault = vault else { return nil }
        return vault.url.appendingPathComponent(relativePath)
    }
}
