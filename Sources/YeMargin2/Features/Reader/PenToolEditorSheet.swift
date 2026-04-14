import SwiftUI

struct PenToolEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onSave: (PenTool) -> Void

    @State private var name: String = ""
    @State private var style: PenTool.Style = .pen
    @State private var color: Color = .black
    @State private var width: CGFloat = 2

    var body: some View {
        VStack(spacing: 20) {
            Text("新建手写工具")
                .font(.title2)
                .bold()

            HStack {
                Text("名称")
                    .frame(width: 60, alignment: .trailing)
                TextField("例如：紫笔", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
            }

            HStack {
                Text("样式")
                    .frame(width: 60, alignment: .trailing)
                Picker("样式", selection: $style) {
                    Text("钢笔").tag(PenTool.Style.pen)
                    Text("荧光笔").tag(PenTool.Style.marker)
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }

            HStack {
                Text("颜色")
                    .frame(width: 60, alignment: .trailing)
                ColorPicker("", selection: $color)
                    .labelsHidden()
                Spacer().frame(width: 160)
            }

            HStack {
                Text("粗细")
                    .frame(width: 60, alignment: .trailing)
                Slider(value: $width, in: 1...10, step: 0.5)
                    .frame(width: 160)
                Text(String(format: "%.1f", width))
                    .monospacedDigit()
                    .frame(width: 30)
            }

            HStack(spacing: 12) {
                Button("取消", role: .cancel) {
                    dismiss()
                }
                .buttonStyle(.bordered)

                Button("添加") {
                    let hex = color.toHex() ?? "000000"
                    let tool = PenTool(
                        id: UUID(),
                        name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "新工具" : name.trimmingCharacters(in: .whitespaces),
                        style: style,
                        colorHex: hex,
                        width: width
                    )
                    onSave(tool)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(minWidth: 340, minHeight: 260)
    }
}

private extension Color {
    func toHex() -> String? {
        let nsColor = NSColor(self)
        guard let rgb = nsColor.usingColorSpace(.sRGB) else { return nil }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        rgb.getRed(&r, green: &g, blue: &b, alpha: &a)
        let rgbValue = (Int(r * 255) << 16) | (Int(g * 255) << 8) | Int(b * 255)
        return String(format: "%06X", rgbValue)
    }
}
