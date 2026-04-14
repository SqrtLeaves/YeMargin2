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
    var activePenTool: PenTool?
    var isEraserSelected: Bool
    var eraserMode: EraserMode
    var isDrawingEnabled: Bool
    var isTextMode: Bool = false
    var selectedTextID: UUID? = nil
    var onAnnotationChanged: (() -> Void)? = nil
    var onTextBoxDrawn: ((PDFPage, NSRect) -> Void)? = nil
    var onTextSelected: ((UUID?) -> Void)? = nil
    var onTextMoved: ((UUID) -> Void)? = nil
    var onTextResized: ((UUID) -> Void)? = nil

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true

        let pdfView = SmoothPDFView()
        pdfView.document = document
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.backgroundColor = .windowBackgroundColor
        pdfView.pageShadowsEnabled = true
        pdfView.translatesAutoresizingMaskIntoConstraints = false

        let overlay = HandwritingOverlayView()
        overlay.setupPDFView(pdfView)
        overlay.activePenTool = activePenTool
        overlay.isEraserSelected = isEraserSelected
        overlay.eraserMode = eraserMode
        overlay.isDrawingEnabled = isDrawingEnabled
        overlay.isTextMode = isTextMode
        overlay.selectedTextID = selectedTextID
        overlay.onAnnotationChanged = onAnnotationChanged
        overlay.onTextBoxDrawn = onTextBoxDrawn
        overlay.onTextSelected = onTextSelected
        overlay.onTextMoved = onTextMoved
        overlay.onTextResized = onTextResized
        overlay.wantsLayer = true
        overlay.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(pdfView)
        container.addSubview(overlay)

        NSLayoutConstraint.activate([
            pdfView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            pdfView.topAnchor.constraint(equalTo: container.topAnchor),
            pdfView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            overlay.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: container.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        DispatchQueue.main.async {
            self.pdfView = pdfView
        }

        context.coordinator.overlay = overlay
        context.coordinator.pdfView = pdfView

        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let overlay = context.coordinator.overlay {
            let wasTextMode = overlay.isTextMode
            overlay.activePenTool = activePenTool
            overlay.isEraserSelected = isEraserSelected
            overlay.eraserMode = eraserMode
            overlay.isDrawingEnabled = isDrawingEnabled
            overlay.isTextMode = isTextMode
            overlay.selectedTextID = selectedTextID
            overlay.onAnnotationChanged = onAnnotationChanged
            overlay.onTextBoxDrawn = onTextBoxDrawn
            if wasTextMode && !isTextMode {
                overlay.commitActiveTextEditor()
            }

            overlay.onTextSelected = onTextSelected
            overlay.onTextMoved = onTextMoved
            overlay.onTextResized = onTextResized
            overlay.updateSelection()
            overlay.syncTextLayers()
        }

        if let pdfView = context.coordinator.pdfView, pdfView.document != document {
            pdfView.document = document
            DispatchQueue.main.async {
                self.pdfView = pdfView
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    class Coordinator {
        weak var overlay: HandwritingOverlayView?
        weak var pdfView: PDFView?

        func commitActiveTextEditor() {
            overlay?.commitActiveTextEditor()
        }

        func beginEditingAnnotation(_ annotation: PDFAnnotation) {
            guard let overlay = overlay, let pdfView = pdfView else { return }
            for i in 0..<pdfView.document!.pageCount {
                guard let page = pdfView.document!.page(at: i) else { continue }
                if page.annotations.contains(where: { $0 === annotation }) {
                    overlay.beginEditingAnnotation(annotation, on: page)
                    return
                }
            }
        }
    }
}
