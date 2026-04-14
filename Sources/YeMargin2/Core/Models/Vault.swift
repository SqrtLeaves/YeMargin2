import Foundation
import SwiftData

@Model
class Vault {
    @Attribute(.unique) var id: UUID
    var name: String
    var path: String
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \PDFDocumentRecord.vault)
    var documents: [PDFDocumentRecord]? = []

    @Relationship(deleteRule: .cascade, inverse: \Folder.vault)
    var folders: [Folder]? = []

    init(name: String, path: String) {
        self.id = UUID()
        self.name = name
        self.path = path
        self.createdAt = Date()
    }

    var url: URL {
        URL(fileURLWithPath: path)
    }
}
