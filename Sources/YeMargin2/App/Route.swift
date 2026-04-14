import Foundation
import SwiftData

enum Route: Hashable {
    case library(Vault)
    case reader(PDFDocumentRecord)
}

// Vault and PDFDocumentRecord already conform to Hashable via SwiftData @Model
// but we need to be careful about transient properties. Since they have stable UUIDs,
// hashing by id is safe.
