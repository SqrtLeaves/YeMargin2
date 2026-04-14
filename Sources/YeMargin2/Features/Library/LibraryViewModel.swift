import SwiftUI
import SwiftData
import PDFKit

enum DocumentSortOption: String, CaseIterable {
    case addedAt = "添加时间"
    case lastOpenedAt = "最近阅读"
    case name = "名称"
}

enum DocumentViewMode: String, CaseIterable {
    case list = "列表"
    case grid = "网格"
}

@MainActor
class LibraryViewModel: ObservableObject {
    let vault: Vault
    @Published var currentFolder: Folder? = nil
    @Published var isBatchEditing = false
    @Published var selectedRecords: Set<UUID> = []
    @Published var selectedCategoryFilter: Category? = nil
    @Published var newFolderName = ""
    @Published var showCreateFolderSheet = false
    @Published var showFileImporter = false
    @Published var showCategorySheet = false
    @Published var showManageCategories = false

    @AppStorage("libraryViewMode") var viewMode: DocumentViewMode = .list
    @AppStorage("librarySortOption") var sortOption: DocumentSortOption = .addedAt

    init(vault: Vault) {
        self.vault = vault
    }

    var visibleDocuments: [PDFDocumentRecord] {
        let base = (vault.documents ?? []).filter { $0.folder?.id == currentFolder?.id && !$0.isInTrash }
        let sorted: [PDFDocumentRecord]
        switch sortOption {
        case .addedAt:
            sorted = base.sorted { $0.addedAt > $1.addedAt }
        case .lastOpenedAt:
            sorted = base.sorted {
                ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast)
            }
        case .name:
            sorted = base.sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
        }
        if let filter = selectedCategoryFilter {
            return sorted.filter { record in
                record.categories?.contains(where: { $0.id == filter.id }) ?? false
            }
        }
        return sorted
    }

    var folders: [Folder] {
        let all = vault.folders ?? []
        return all.filter { $0.parent?.id == currentFolder?.id }.sorted { $0.name < $1.name }
    }

    func folderPath() -> [Folder]? {
        guard let start = currentFolder else { return nil }
        var path: [Folder] = []
        var folder: Folder? = start
        while let f = folder {
            path.insert(f, at: 0)
            folder = f.parent
        }
        return path
    }

    func enter(folder: Folder) {
        withAnimation(.easeInOut(duration: 0.15)) {
            currentFolder = folder
            selectedRecords.removeAll()
        }
    }

    func goToRoot() {
        withAnimation(.easeInOut(duration: 0.15)) {
            currentFolder = nil
            selectedRecords.removeAll()
        }
    }

    func goTo(folder: Folder) {
        withAnimation(.easeInOut(duration: 0.15)) {
            currentFolder = folder
            selectedRecords.removeAll()
        }
    }

    func toggleSelection(_ record: PDFDocumentRecord) {
        if selectedRecords.contains(record.id) {
            selectedRecords.remove(record.id)
        } else {
            selectedRecords.insert(record.id)
        }
    }

    func finishBatchEditing() {
        isBatchEditing = false
        selectedRecords.removeAll()
    }

    // MARK: - Actions

    func createFolder(in context: ModelContext) async {
        let name = newFolderName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        do {
            let folder = try await VaultManager.shared.createFolder(named: name, in: vault, parent: currentFolder)
            context.insert(folder)
            try context.save()
            newFolderName = ""
            showCreateFolderSheet = false
        } catch {
            print("创建文件夹失败: \(error)")
        }
    }

    func deleteFolder(_ folder: Folder, in context: ModelContext) async {
        if let url = folder.url {
            try? FileManager.default.removeItem(at: url)
        }
        context.delete(folder)
        try? context.save()
        if currentFolder?.id == folder.id {
            currentFolder = folder.parent
        }
    }

    func addPDF(from url: URL, in context: ModelContext) async {
        let started = url.startAccessingSecurityScopedResource()
        defer { if started { url.stopAccessingSecurityScopedResource() } }
        let targetFolder = currentFolder
        do {
            let record = try await VaultManager.shared.addPDF(to: vault, from: url)
            record.folder = targetFolder
            context.insert(record)
            try context.save()
        } catch {
            print("添加 PDF 失败: \(error)")
        }
    }

    func moveRecord(_ record: PDFDocumentRecord, to folder: Folder?, in context: ModelContext) async {
        do {
            try await VaultManager.shared.movePDF(record: record, to: folder)
            try context.save()
        } catch {
            print("移动失败: \(error)")
        }
    }

    func deleteRecord(_ record: PDFDocumentRecord, in context: ModelContext) {
        record.isInTrash = true
        try? context.save()
    }

    func renameRecord(_ record: PDFDocumentRecord, to newTitle: String, in context: ModelContext) async {
        let trimmed = newTitle.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        do {
            try await VaultManager.shared.renamePDF(record: record, to: trimmed)
            try context.save()
        } catch {
            print("重命名失败: \(error)")
        }
    }

    func batchMove(to folder: Folder?, in context: ModelContext) async {
        let records = visibleDocuments.filter { selectedRecords.contains($0.id) }
        for record in records {
            await moveRecord(record, to: folder, in: context)
        }
        selectedRecords.removeAll()
    }

    func batchDelete(in context: ModelContext) {
        let records = visibleDocuments.filter { selectedRecords.contains($0.id) }
        for record in records {
            record.isInTrash = true
        }
        try? context.save()
        selectedRecords.removeAll()
        isBatchEditing = false
    }

    func batchAssignCategory(_ category: Category, in context: ModelContext) {
        let records = visibleDocuments.filter { selectedRecords.contains($0.id) }
        for record in records {
            if !(record.categories?.contains(where: { $0.id == category.id }) ?? false) {
                if record.categories == nil { record.categories = [] }
                record.categories?.append(category)
            }
        }
        try? context.save()
        selectedRecords.removeAll()
        isBatchEditing = false
    }

    func toggleCategory(_ record: PDFDocumentRecord, _ category: Category, in context: ModelContext) {
        if record.categories == nil { record.categories = [] }
        if let index = record.categories?.firstIndex(where: { $0.id == category.id }) {
            record.categories?.remove(at: index)
        } else {
            record.categories?.append(category)
        }
        try? context.save()
    }
}
