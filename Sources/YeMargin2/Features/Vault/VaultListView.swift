import SwiftUI
import SwiftData

struct VaultListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Vault.createdAt, order: .reverse) private var vaults: [Vault]

    @Binding var navigationPath: NavigationPath
    @State private var showCreateSheet = false
    @State private var newVaultName = ""
    @State private var selectedVault: Vault?

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedVault) {
                ForEach(vaults) { vault in
                    NavigationLink(value: vault) {
                        VaultRow(vault: vault)
                    }
                }
                .onDelete(perform: deleteVaults)
            }
            .listStyle(.sidebar)
            .navigationTitle("Vaults")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showCreateSheet = true
                    } label: {
                        Label("新建 Vault", systemImage: "folder.badge.plus")
                    }
                }
            }
        } detail: {
            if let vault = selectedVault {
                LibraryView(vault: vault, navigationPath: $navigationPath)
            } else {
                emptyState
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            CreateVaultSheet { name, url in
                Task {
                    do {
                        let vault = try await VaultManager.shared.createVault(named: name, at: url)
                        modelContext.insert(vault)
                        try? modelContext.save()
                        await MainActor.run {
                            selectedVault = vault
                        }
                    } catch {
                        print("创建 Vault 失败: \(error)")
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "archivebox")
                .font(.system(size: 56))
                .foregroundColor(.secondary)
            Text("选择一个 Vault 开始")
                .font(.title3)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func deleteVaults(offsets: IndexSet) {
        for index in offsets {
            let vault = vaults[index]
            Task {
                try? await VaultManager.shared.deleteVault(vault: vault)
                modelContext.delete(vault)
                try? modelContext.save()
            }
        }
    }
}

struct VaultRow: View {
    let vault: Vault

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "archivebox.fill")
                .font(.title2)
                .foregroundColor(.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(vault.name)
                    .font(.headline)
                Text(vault.url.lastPathComponent)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            let validCount = vault.documents?.filter { !$0.isInTrash }.count ?? 0
            Text("\(validCount) 本")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct CreateVaultSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onCreate: (String, URL) -> Void

    @State private var name = ""
    @State private var showDirectoryPicker = false

    var body: some View {
        VStack(spacing: 20) {
            Text("新建 Vault")
                .font(.title2)
                .bold()

            TextField("Vault 名称", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(width: 280)

            HStack(spacing: 12) {
                Button("取消", role: .cancel) {
                    dismiss()
                }
                .buttonStyle(.bordered)

                Button("创建") {
                    showDirectoryPicker = true
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(minWidth: 320, minHeight: 160)
        .fileImporter(
            isPresented: $showDirectoryPicker,
            allowedContentTypes: [.directory],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                onCreate(name.trimmingCharacters(in: .whitespaces), url)
                dismiss()
            case .failure(let error):
                print("选择目录失败: \(error)")
            }
        }
    }
}
