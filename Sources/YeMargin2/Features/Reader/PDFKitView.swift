import SwiftUI
import PDFKit

// MARK: - SmoothPDFView
/// 自定义 PDFView，拦截 macOS 触控板双指缩放事件，实现丝滑可控的放大缩小
class SmoothPDFView: PDFView {
    override func magnify(with event: NSEvent) {
        if self.autoScales {
            self.autoScales = false
        }

        let magnification = event.magnification
        let currentScale = self.scaleFactor
        let newScale = currentScale * (1.0 + magnification)
        let clampedScale = max(0.1, min(5.0, newScale))
        self.scaleFactor = clampedScale
    }
}

// MARK: - PDFKitView
struct PDFKitView: NSViewRepresentable {
    let document: PDFDocument
    @Binding var pdfView: PDFView?

    func makeNSView(context: Context) -> PDFView {
        let pdfView = SmoothPDFView()
        pdfView.document = document
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.backgroundColor = .windowBackgroundColor
        pdfView.pageShadowsEnabled = true

        DispatchQueue.main.async {
            self.pdfView = pdfView
        }
        return pdfView
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document != document {
            nsView.document = document
            DispatchQueue.main.async {
                self.pdfView = nsView
            }
        }
    }
}
