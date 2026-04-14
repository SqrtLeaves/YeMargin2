import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LibraryView: View {
    @StateObject private var viewModel: LibraryViewModel
    @Binding var navigationPath: NavigationPath
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.createdAt) private var allCategories: [Category]
    @State private var renamingRecord: PDFDocumentRecord?
    @State private var renameText = ""

    init(vault: Vault, navigationPath: Binding<NavigationPath>) {
        self._viewModel = StateObject(wrappedValue: LibraryViewModel(vault: vault))
        self._navigationPath = navigationPath
    }

    var body: some View {
        VStack(spacing: 0) {
            BreadcrumbBar(
                vaultName: viewModel.vault.name,
                folderPath: viewModel.folderPath() ?? [],
                currentFolder: viewModel.currentFolder,
                onVaultTapped: { viewModel.goToRoot() },
                onFolderTapped: { viewModel.goTo(folder: $0) }
            )

            Divider()

            if !viewModel.isBatchEditing {
                CategoryFilterBar(
                    vault: viewModel.vault,
                    selectedFilter: $viewModel.selectedCategoryFilter,
                    onManage: { viewModel.showManageCategories = true }
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }

            contentScrollView
        }
        .frame(minWidth: 700, minHeight: 500)
        .navigationTitle(viewModel.vault.name)
        .toolbar { toolbarItems }
        .fileImporter(
            isPresented: $viewModel.showFileImporter,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: true
        ) { result in
            handleImport(result: result)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers: providers)
        }
        .sheet(isPresented: $viewModel.showCreateFolderSheet) {
            CreateFolderSheet(name: $viewModel.newFolderName) {
                Task { await viewModel.createFolder(in: modelContext) }
            }
        }
        .sheet(isPresented: $viewModel.showManageCategories) {
            ManageCategoriesSheet()
        }
        .sheet(item: $renamingRecord) { record in
            RenameSheet(title: record.title) { newTitle in
                Task {
                    await viewModel.renameRecord(record, to: newTitle, in: modelContext)
                    renamingRecord = nil
                }
            } onCancel: {
                renamingRecord = nil
            }
        }
        .confirmationDialog("添加分类", isPresented: $viewModel.showCategorySheet, titleVisibility: .visible) {
            ForEach(allCategories, id: \.id) { category in
                Button(category.name) {
                    viewModel.batchAssignCategory(category, in: modelContext)
                }
            }
            Button("管理分类") {
                viewModel.showManageCategories = true
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("为选中的 \(viewModel.selectedRecords.count) 个文档添加分类")
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if viewModel.isBatchEditing {
                Button("完成") {
                    viewModel.finishBatchEditing()
                }
                .buttonStyle(.borderedProminent)

                Menu("批量操作") {
                    if !viewModel.folders.isEmpty {
                        Menu("移动到") {
                            ForEach(viewModel.folders) { folder in
                                Button(folder.name) {
                                    Task { await viewModel.batchMove(to: folder, in: modelContext) }
                                }
                            }
                            Button("根目录") {
                                Task { await viewModel.batchMove(to: nil, in: modelContext) }
                            }
                        }
                    }

                    Button("添加分类") {
                        viewModel.showCategorySheet = true
                    }

                    Button(role: .destructive) {
                        viewModel.batchDelete(in: modelContext)
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
                .disabled(viewModel.selectedRecords.isEmpty)
            } else {
                Button {
                    viewModel.showCreateFolderSheet = true
                } label: {
                    Label("新建文件夹", systemImage: "folder.badge.plus")
                }

                Button {
                    viewModel.showFileImporter = true
                } label: {
                    Label("添加 PDF", systemImage: "plus")
                }

                Picker("视图", selection: $viewModel.viewMode) {
                    ForEach(DocumentViewMode.allCases, id: \.self) { mode in
                        Label(mode.rawValue, systemImage: mode == .list ? "list.bullet" : "square.grid.2x2")
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 120)

                Menu {
                    ForEach(DocumentSortOption.allCases, id: \.self) { option in
                        Button {
                            viewModel.sortOption = option
                        } label: {
                            HStack {
                                Text(option.rawValue)
                                if viewModel.sortOption == option {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label("排序", systemImage: "arrow.up.arrow.down")
                }

                Button {
                    viewModel.isBatchEditing = true
                } label: {
                    Label("选择", systemImage: "checkmark.circle")
                }
            }
        }
    }

    @ViewBuilder
    private var contentScrollView: some View {
        ScrollView {
            if !viewModel.folders.isEmpty {
                folderSection
            }

            if !viewModel.visibleDocuments.isEmpty {
                documentSection
            }

            if viewModel.folders.isEmpty && viewModel.visibleDocuments.isEmpty {
                Text("此目录为空")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 200)
            }
        }
    }

    @ViewBuilder
    private var folderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("文件夹")
                .font(.headline)
                .padding(.horizontal, 12)

            if viewModel.viewMode == .list {
                VStack(spacing: 0) {
                    ForEach(viewModel.folders) { folder in
                        Button {
                            if !viewModel.isBatchEditing {
                                viewModel.enter(folder: folder)
                            }
                        } label: {
                            FolderRow(folder: folder)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if !viewModel.isBatchEditing {
                                Button(role: .destructive) {
                                    Task { await viewModel.deleteFolder(folder, in: modelContext) }
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                    }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], spacing: 12) {
                    ForEach(viewModel.folders) { folder in
                        Button {
                            if !viewModel.isBatchEditing {
                                viewModel.enter(folder: folder)
                            }
                        } label: {
                            FolderGridItem(folder: folder)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if !viewModel.isBatchEditing {
                                Button(role: .destructive) {
                                    Task { await viewModel.deleteFolder(folder, in: modelContext) }
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var documentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("PDF 文档")
                    .font(.headline)
                Spacer()
                if viewModel.isBatchEditing {
                    Text("已选 \(viewModel.selectedRecords.count)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 12)

            if viewModel.viewMode == .list {
                VStack(spacing: 0) {
                    ForEach(viewModel.visibleDocuments) { record in
                        HStack(spacing: 0) {
                            if viewModel.isBatchEditing {
                                Image(systemName: viewModel.selectedRecords.contains(record.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(.accentColor)
                                    .padding(.trailing, 8)
                                    .onTapGesture {
                                        viewModel.toggleSelection(record)
                                    }
                            }

                            Button {
                                if viewModel.isBatchEditing {
                                    viewModel.toggleSelection(record)
                                } else {
                                    openReader(for: record)
                                }
                            } label: {
                                DocumentRow(record: record)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if !viewModel.isBatchEditing {
                                    contextMenu(for: record)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(viewModel.selectedRecords.contains(record.id) ? Color.accentColor.opacity(0.1) : Color.clear)
                    }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 16) {
                    ForEach(viewModel.visibleDocuments) { record in
                        ZStack(alignment: .topLeading) {
                            Button {
                                if viewModel.isBatchEditing {
                                    viewModel.toggleSelection(record)
                                } else {
                                    openReader(for: record)
                                }
                            } label: {
                                DocumentGridItem(record: record)
                            }
                            .buttonStyle(.plain)

                            if viewModel.isBatchEditing {
                                Image(systemName: viewModel.selectedRecords.contains(record.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundColor(.accentColor)
                                    .shadow(radius: 1)
                                    .padding(6)
                            }
                        }
                        .contextMenu {
                            if !viewModel.isBatchEditing {
                                contextMenu(for: record)
                            }
                        }
                        .background(viewModel.selectedRecords.contains(record.id) ? Color.accentColor.opacity(0.1) : Color.clear)
                        .cornerRadius(8)
                    }
                }
                .padding(.horizontal, 12)
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func contextMenu(for record: PDFDocumentRecord) -> some View {
        if !viewModel.folders.isEmpty {
            Menu("移动到") {
                ForEach(viewModel.folders) { folder in
                    Button(folder.name) {
                        Task { await viewModel.moveRecord(record, to: folder, in: modelContext) }
                    }
                }
                Button("根目录") {
                    Task { await viewModel.moveRecord(record, to: nil, in: modelContext) }
                }
            }
        }

        Button {
            renamingRecord = record
            renameText = record.title
        } label: {
            Label("重命名", systemImage: "pencil")
        }

        Menu("分类") {
            ForEach(allCategories, id: \.id) { category in
                let isAssigned = record.categories?.contains(where: { $0.id == category.id }) ?? false
                Button {
                    viewModel.toggleCategory(record, category, in: modelContext)
                } label: {
                    HStack {
                        Text(category.name)
                        if isAssigned {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            Divider()
            Button("管理分类") {
                viewModel.showManageCategories = true
            }
        }

        Button(role: .destructive) {
            viewModel.deleteRecord(record, in: modelContext)
        } label: {
            Label("删除", systemImage: "trash")
        }
    }

    private func openReader(for record: PDFDocumentRecord) {
        navigationPath.append(record)
    }

    private func handleImport(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                Task { await viewModel.addPDF(from: url, in: modelContext) }
            }
        case .failure(let error):
            print("导入失败: \(error)")
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async {
                    guard let url = url,
                          url.pathExtension.lowercased() == "pdf" else { return }
                    Task { await self.viewModel.addPDF(from: url, in: self.modelContext) }
                }
            }
            handled = true
        }
        return handled
    }
}

struct RenameSheet: View {
    let title: String
    let onConfirm: (String) -> Void
    let onCancel: () -> Void

    @State private var text: String = ""

    init(title: String, onConfirm: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.title = title
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _text = State(initialValue: title)
    }

    var body: some View {
        VStack(spacing: 20) {
            Text("重命名")
                .font(.title2)
                .bold()

            TextField("名称", text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 280)

            HStack(spacing: 12) {
                Button("取消", role: .cancel) {
                    onCancel()
                }
                .buttonStyle(.bordered)

                Button("确认") {
                    let trimmed = text.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty {
                        onConfirm(trimmed)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(minWidth: 320, minHeight: 160)
    }
}
