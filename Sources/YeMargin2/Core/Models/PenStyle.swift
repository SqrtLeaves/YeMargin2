import AppKit
import SwiftUI

enum PenStyle: Equatable, Hashable {
    case pen(color: NSColor, width: CGFloat)
    case marker(color: NSColor, width: CGFloat)
    case eraser(width: CGFloat)

    static let `default` = PenStyle.pen(color: .black, width: 2.0)

    static let presets: [PenStyle] = [
        .pen(color: .black, width: 2.0),
        .pen(color: .red, width: 2.0),
        .pen(color: .blue, width: 2.0),
        .marker(color: .systemYellow.withAlphaComponent(0.4), width: 8.0),
        .eraser(width: 12.0)
    ]

    var isEraser: Bool {
        if case .eraser = self { return true }
        return false
    }

    var displayName: String {
        switch self {
        case .pen(let color, _):
            if color == .black { return "黑笔" }
            if color == .red { return "红笔" }
            if color == .blue { return "蓝笔" }
            return "钢笔"
        case .marker: return "荧光笔"
        case .eraser: return "橡皮擦"
        }
    }

    var iconColor: Color {
        switch self {
        case .pen(let color, _):
            return Color(nsColor: color)
        case .marker(let color, _):
            return Color(nsColor: color)
        case .eraser:
            return Color.primary
        }
    }

    var iconName: String {
        switch self {
        case .pen: return "pencil"
        case .marker: return "highlighter"
        case .eraser: return "eraser"
        }
    }
}
