import SwiftUI

struct CreateFolderSheet: View {
    @Binding var name: String
    var onCreate: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Text("新建文件夹")
                .font(.title2)
                .bold()

            TextField("文件夹名称", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(width: 280)

            HStack(spacing: 12) {
                Button("取消", role: .cancel) {
                    dismiss()
                }
                .buttonStyle(.bordered)

                Button("创建") {
                    onCreate()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(minWidth: 320, minHeight: 160)
    }
}
