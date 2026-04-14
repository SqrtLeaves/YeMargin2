import SwiftUI
import SwiftData

struct CategoryFilterBar: View {
    @Query(sort: \Category.createdAt) private var allCategories: [Category]
    let vault: Vault
    @Binding var selectedFilter: Category?
    var onManage: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterButton(nil)

                ForEach(vaultCategories(), id: \.id) { category in
                    filterButton(category)
                }

                Button(action: onManage) {
                    Image(systemName: "tag")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.secondary.opacity(0.1))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("管理分类")
            }
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private func filterButton(_ category: Category?) -> some View {
        let isSelected = selectedFilter?.id == category?.id
        Button {
            selectedFilter = category
        } label: {
            Text(category?.name ?? "全部")
                .font(.caption)
                .fontWeight(isSelected ? .bold : .regular)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    isSelected
                    ? (category.map { Color(hex: $0.colorHex) } ?? Color.accentColor)
                    : (category.map { Color(hex: $0.colorHex).opacity(0.2) } ?? Color.secondary.opacity(0.15))
                )
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func vaultCategories() -> [Category] {
        let base = (vault.documents ?? []).filter { !$0.isInTrash }
        var cats: Set<UUID> = []
        for doc in base {
            for cat in doc.categories ?? [] {
                cats.insert(cat.id)
            }
        }
        return allCategories.filter { cats.contains($0.id) }
    }
}
