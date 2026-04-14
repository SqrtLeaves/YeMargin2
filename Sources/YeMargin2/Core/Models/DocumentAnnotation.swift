import Foundation
import SwiftData

@Model
class DocumentAnnotation {
    @Attribute(.unique) var id: UUID
    var pageIndex: Int
    var type: String
    var payloadData: Data
    var createdAt: Date

    var document: PDFDocumentRecord?

    init(pageIndex: Int, type: String, payloadData: Data, document: PDFDocumentRecord? = nil) {
        self.id = UUID()
        self.pageIndex = pageIndex
        self.type = type
        self.payloadData = payloadData
        self.createdAt = Date()
        self.document = document
    }
}
