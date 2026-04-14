import Foundation
import AppKit
import SwiftUI

struct PenTool: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var name: String
    var style: Style
    var colorHex: String
    var width: CGFloat

    enum Style: String, Codable {
        case pen, marker
    }

    var color: Color {
        Color(hex: colorHex)
    }

    var nsColor: NSColor {
        NSColor(color)
    }

    var displayIcon: String {
        switch style {
        case .pen: return "pencil"
        case .marker: return "highlighter"
        }
    }
}

enum EraserMode: String, Codable, CaseIterable {
    case pixel = "像素"
    case object = "对象"
}
