import Foundation
import AppKit
import PDFKit

/// A FreeText annotation that PDFKit will never render on screen.
/// We use this to store text-annotation data while drawing the text ourselves via CATextLayer,
/// avoiding PDFKit's forced yellow background on native FreeText annotations.
class HiddenFreeTextAnnotation: PDFAnnotation {
    override var shouldDisplay: Bool {
        get { false }
        set { /* PDFKit requires a setter because the base property is read-write; we ignore writes. */ }
    }
}

struct InkPoint: Codable, Equatable {
    let x: CGFloat
    let y: CGFloat

    var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }

    init(_ point: NSPoint) {
        self.x = point.x
        self.y = point.y
    }
}

struct InkAnnotationPayload: Codable, Equatable {
    let strokeID: UUID
    let colorHex: String
    let lineWidth: CGFloat
    let isMarker: Bool
    let points: [InkPoint]
}

struct HighlightAnnotationPayload: Codable, Equatable {
    let boundsX: CGFloat
    let boundsY: CGFloat
    let boundsWidth: CGFloat
    let boundsHeight: CGFloat
    let colorHex: String
}

struct TextAnnotationPayload: Codable, Equatable {
    let textID: UUID
    let boundsX: CGFloat
    let boundsY: CGFloat
    let boundsWidth: CGFloat
    let boundsHeight: CGFloat
    let content: String
    let colorHex: String
    let fontSize: CGFloat
}

extension NSColor {
    convenience init?(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r, g, b: UInt64
        switch hex.count {
        case 3:
            (r, g, b) = ((int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (r, g, b) = (int >> 16, int >> 8 & 0xFF, int & 0xFF)
        default:
            return nil
        }
        self.init(srgbRed: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, alpha: 1.0)
    }

    var hexString: String {
        guard let rgbColor = usingColorSpace(.sRGB) else {
            return "000000"
        }
        let r = Int((rgbColor.redComponent * 255).rounded())
        let g = Int((rgbColor.greenComponent * 255).rounded())
        let b = Int((rgbColor.blueComponent * 255).rounded())
        return String(format: "%02X%02X%02X", r, g, b)
    }
}
