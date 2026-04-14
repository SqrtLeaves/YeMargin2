import SwiftUI
import SwiftData

struct ManageCategoriesSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Category.createdAt) private var categories: [Category]

    @State private var newName = ""
    @State private var selectedColor = "FF6B6B"

    private let presetColors = [
        "FF6B6B", "4ECDC4", "45B7D1", "96CEB4",
        "FFEAA7", "DDA0DD", "98D8C8", "F7DC6F"
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("管理分类")
                    .font(.title2)
                    .bold()
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }
            .padding()

            Divider()

            List {
                Section("现有分类") {
                    ForEach(categories) { category in
                        HStack(spacing: 12) {
                            Circle()
                                .fill(Color(hex: category.colorHex))
                                .frame(width: 14, height: 14)
                            Text(category.name)
                            Spacer()
                            Button(role: .destructive) {
                                deleteCategory(category)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundColor(.red)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("新建分类") {
                    HStack(spacing: 12) {
                        TextField("分类名称", text: $newName)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)

                        HStack(spacing: 6) {
                            ForEach(presetColors, id: \.self) { color in
                                Circle()
                                    .fill(Color(hex: color))
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.primary, lineWidth: selectedColor == color ? 2 : 0)
                                    )
                                    .onTapGesture {
                                        selectedColor = color
                                    }
                            }
                        }

                        Spacer()

                        Button("添加") {
                            addCategory()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.inset)
        }
        .frame(minWidth: 460, minHeight: 320)
    }

    private func addCategory() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let category = Category(name: name, colorHex: selectedColor)
        modelContext.insert(category)
        try? modelContext.save()
        newName = ""
    }

    private func deleteCategory(_ category: Category) {
        modelContext.delete(category)
        try? modelContext.save()
    }
}
