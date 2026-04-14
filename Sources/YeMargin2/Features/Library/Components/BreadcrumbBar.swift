import SwiftUI

struct BreadcrumbBar: View {
    let vaultName: String
    let folderPath: [Folder]
    let currentFolder: Folder?
    var onVaultTapped: () -> Void
    var onFolderTapped: (Folder) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onVaultTapped) {
                Text(vaultName)
                    .fontWeight(currentFolder == nil ? .semibold : .regular)
            }
            .buttonStyle(.plain)

            ForEach(folderPath) { folder in
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Button {
                    onFolderTapped(folder)
                } label: {
                    Text(folder.name)
                        .fontWeight(currentFolder?.id == folder.id ? .semibold : .regular)
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
