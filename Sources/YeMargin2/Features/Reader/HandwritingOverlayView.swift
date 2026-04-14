import SwiftUI
import PDFKit
import QuartzCore

// MARK: - HandwritingOverlayView (NSView)
class HandwritingOverlayView: NSView {
    weak var pdfView: PDFView?
    var activePenTool: PenTool?
    var eraserMode: EraserMode = .object
    var isDrawingEnabled: Bool = false
    var isTextMode: Bool = false
    var isEraserSelected: Bool = false
    var onAnnotationChanged: (() -> Void)?
    var onTextBoxDrawn: ((PDFPage, NSRect) -> Void)?
    var selectedTextID: UUID?
    var onTextSelected: ((UUID?) -> Void)?
    var onTextMoved: ((UUID) -> Void)?
    var onTextResized: ((UUID) -> Void)?

    private var currentPath: NSBezierPath?
    private var currentShapeLayer: CAShapeLayer?
    private var currentPage: PDFPage?
    private var pagePoints: [NSPoint] = []

    // Text box drawing state
    private var isDrawingTextBox = false
    private var textBoxStartViewPoint = NSPoint.zero
    private var textBoxStartPage: PDFPage?
    private var textBoxPreviewLayer: CAShapeLayer?

    // Text interaction state
    private var isDraggingText = false
    private var isResizingText = false
    private var resizeHandleIndex = -1
    private var dragStartViewPoint = NSPoint.zero
    private var dragStartBounds = NSRect.zero
    private var dragStartPage: PDFPage?
    private var dragAnnotationID: UUID?
    private var selectionLayer: CAShapeLayer?

    // Inline editor
    private var activeTextEditor: NSTextView?
    private var activeTextEditorContainer: NSScrollView?
    private var editingAnnotation: PDFAnnotation?
    private var editingPage: PDFPage?

    // Custom text rendering layers (to bypass PDFKit's forced yellow background on FreeText)
    private var textLayers: [UUID: CATextLayer] = [:]
    private var scaleObserver: NSKeyValueObservation?
    private var scrollObserver: NSObjectProtocol?

    override var acceptsFirstResponder: Bool { true }

    deinit {
        if let observer = scrollObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func setupPDFView(_ pdfView: PDFView) {
        self.pdfView = pdfView
        scaleObserver = pdfView.observe(\.scaleFactor, options: [.new]) { [weak self] _, _ in
            self?.syncTextLayers()
            self?.drawSelectionFrame()
            self?.updateActiveTextEditorFrame()
        }
        if let scrollView = pdfView.subviews.first(where: { $0 is NSScrollView }) as? NSScrollView {
            scrollView.contentView.postsBoundsChangedNotifications = true
            scrollObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                self?.syncTextLayers()
                self?.drawSelectionFrame()
                self?.updateActiveTextEditorFrame()
            }
        }
    }

    private func updateActiveTextEditorFrame() {
        guard let pdfView = pdfView,
              let annotation = editingAnnotation,
              let page = editingPage else { return }
        let viewBounds = pdfView.convert(annotation.bounds, from: page)
        activeTextEditorContainer?.frame = viewBounds
    }

    // MARK: - Public

    func commitActiveTextEditor() {
        guard let editor = activeTextEditor,
              let annotation = editingAnnotation,
              let page = editingPage else { return }

        let text = editor.string
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            page.removeAnnotation(annotation)
            if selectedTextID != nil {
                onTextSelected?(nil)
                removeSelectionFrame()
            }
        } else {
            annotation.contents = text
        }

        activeTextEditorContainer?.removeFromSuperview()
        activeTextEditor = nil
        activeTextEditorContainer = nil
        editingAnnotation = nil
        editingPage = nil

        forceRedraw(pdfView: pdfView, page: page)
        onAnnotationChanged?()
        syncTextLayers()
    }

    func beginEditingAnnotation(_ annotation: PDFAnnotation, on page: PDFPage) {
        commitActiveTextEditor()

        guard let pdfView = pdfView else { return }
        let viewBounds = pdfView.convert(annotation.bounds, from: page)

        let scrollView = NSScrollView(frame: viewBounds)
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.backgroundColor = .clear
        scrollView.drawsBackground = false

        let textView = NSTextView(frame: scrollView.bounds)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width, .height]
        textView.textContainer?.containerSize = NSSize(width: scrollView.bounds.width, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.isRichText = false
        textView.isFieldEditor = false
        textView.string = annotation.contents ?? ""
        textView.font = annotation.font ?? NSFont.systemFont(ofSize: 16)
        textView.textColor = annotation.fontColor ?? .black
        textView.insertionPointColor = annotation.fontColor ?? .black

        scrollView.documentView = textView
        addSubview(scrollView)

        activeTextEditorContainer = scrollView
        activeTextEditor = textView
        editingAnnotation = annotation
        editingPage = page

        window?.makeFirstResponder(textView)
        textView.selectAll(nil)

        // Hide the corresponding CATextLayer while editing to avoid double text
        if let userName = annotation.userName,
           let textID = UUID(uuidString: userName.replacingOccurrences(of: "text:", with: "")) {
            textLayers[textID]?.isHidden = true
        }
    }

    func updateSelection() {
        syncTextLayers()
        drawSelectionFrame()
    }

    func syncTextLayers() {
        guard let pdfView = pdfView, let document = pdfView.document else { return }

        var currentIDs: Set<UUID> = []

        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            for annotation in page.annotations {
                guard annotation.type == "FreeText",
                      let userName = annotation.userName,
                      let textID = UUID(uuidString: userName.replacingOccurrences(of: "text:", with: "")) else { continue }

                currentIDs.insert(textID)
                let viewBounds = pdfView.convert(annotation.bounds, from: page)

                if let existingLayer = textLayers[textID] {
                    existingLayer.frame = viewBounds
                    existingLayer.string = annotation.contents ?? ""
                    existingLayer.fontSize = annotation.font?.pointSize ?? 16
                    existingLayer.foregroundColor = (annotation.fontColor ?? .black).cgColor
                    existingLayer.isHidden = false
                } else {
                    let textLayer = CATextLayer()
                    textLayer.frame = viewBounds
                    textLayer.string = annotation.contents ?? ""
                    textLayer.fontSize = annotation.font?.pointSize ?? 16
                    textLayer.foregroundColor = (annotation.fontColor ?? .black).cgColor
                    textLayer.backgroundColor = NSColor.clear.cgColor
                    textLayer.isWrapped = true
                    textLayer.alignmentMode = .left
                    textLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
                    if let font = annotation.font {
                        textLayer.font = CTFontCreateWithFontDescriptor(font.fontDescriptor as CTFontDescriptor, 0, nil)
                    }
                    layer?.addSublayer(textLayer)
                    textLayers[textID] = textLayer
                }
            }
        }

        // Remove layers for deleted annotations
        let idsToRemove = textLayers.keys.filter { !currentIDs.contains($0) }
        for id in idsToRemove {
            textLayers[id]?.removeFromSuperlayer()
            textLayers.removeValue(forKey: id)
        }
    }

    // MARK: - Mouse Events

    override func mouseDown(with event: NSEvent) {
        guard let pdfView = pdfView else {
            super.mouseDown(with: event)
            return
        }

        let location = pdfView.convert(event.locationInWindow, from: nil)

        // If clicking inside active text editor, let it handle the event
        if let container = activeTextEditorContainer, container.frame.contains(location) {
            super.mouseDown(with: event)
            return
        }

        // Click outside editor: commit first
        commitActiveTextEditor()

        if isTextMode {
            // Try hitting existing text annotation
            if let hit = hitTestTextAnnotation(at: location) {
                if event.clickCount == 2 {
                    onTextSelected?(hit.id)
                    drawSelectionFrame()
                    beginEditingAnnotation(hit.annotation, on: hit.page)
                    return
                }

                dragAnnotationID = hit.id
                dragStartPage = hit.page
                dragStartBounds = hit.annotation.bounds
                dragStartViewPoint = location
                onTextSelected?(hit.id)

                let viewBounds = pdfView.convert(hit.annotation.bounds, from: hit.page)
                let handles = handleBoundsFor(viewBounds)
                if let idx = handles.firstIndex(where: { $0.insetBy(dx: -4, dy: -4).contains(location) }) {
                    isResizingText = true
                    resizeHandleIndex = idx
                } else {
                    isDraggingText = true
                }
                drawSelectionFrame()
                return
            }

            // Start drawing new text box
            guard let page = pdfView.page(for: location, nearest: true) else {
                super.mouseDown(with: event)
                return
            }
            textBoxStartViewPoint = location
            textBoxStartPage = page
            isDrawingTextBox = true

            if selectedTextID != nil {
                onTextSelected?(nil)
                removeSelectionFrame()
            }
            return
        }

        // Try text annotation interaction even in non-text modes
        if let hit = hitTestTextAnnotation(at: location) {
            if event.clickCount == 2 {
                beginEditingAnnotation(hit.annotation, on: hit.page)
                return
            }

            dragAnnotationID = hit.id
            dragStartPage = hit.page
            dragStartBounds = hit.annotation.bounds
            dragStartViewPoint = location
            onTextSelected?(hit.id)

            let viewBounds = pdfView.convert(hit.annotation.bounds, from: hit.page)
            let handles = handleBoundsFor(viewBounds)
            if let idx = handles.firstIndex(where: { $0.insetBy(dx: -4, dy: -4).contains(location) }) {
                isResizingText = true
                resizeHandleIndex = idx
            } else {
                isDraggingText = true
            }
            drawSelectionFrame()
            return
        }

        if selectedTextID != nil {
            onTextSelected?(nil)
            removeSelectionFrame()
        }

        guard isDrawingEnabled else {
            super.mouseDown(with: event)
            return
        }

        if isEraserSelected {
            erase(at: location)
            return
        }

        guard let page = pdfView.page(for: location, nearest: true),
              let tool = activePenTool else {
            super.mouseDown(with: event)
            return
        }

        currentPage = page
        let pagePoint = pdfView.convert(location, to: page)
        pagePoints = [pagePoint]

        let path = NSBezierPath()
        path.move(to: location)
        currentPath = path

        let shapeLayer = CAShapeLayer()
        shapeLayer.path = path.cgPath
        shapeLayer.frame = bounds
        shapeLayer.lineCap = .round
        shapeLayer.lineJoin = .round
        shapeLayer.fillColor = NSColor.clear.cgColor
        shapeLayer.strokeColor = tool.nsColor.cgColor
        shapeLayer.lineWidth = tool.width * pdfView.scaleFactor

        if tool.style == .marker {
            shapeLayer.opacity = 0.35
        }

        layer?.addSublayer(shapeLayer)
        currentShapeLayer = shapeLayer
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pdfView = pdfView else {
            super.mouseDragged(with: event)
            return
        }

        let location = pdfView.convert(event.locationInWindow, from: nil)

        if isDrawingTextBox {
            let rect = NSRect(
                x: min(textBoxStartViewPoint.x, location.x),
                y: min(textBoxStartViewPoint.y, location.y),
                width: abs(location.x - textBoxStartViewPoint.x),
                height: abs(location.y - textBoxStartViewPoint.y)
            )
            updateTextBoxPreview(rect: rect)
            return
        }

        if isDraggingText, let page = dragStartPage, let annotationID = dragAnnotationID {
            let deltaX = (location.x - dragStartViewPoint.x) / max(pdfView.scaleFactor, 0.001)
            let deltaY = (location.y - dragStartViewPoint.y) / max(pdfView.scaleFactor, 0.001)

            if let annotation = findTextAnnotation(by: annotationID) {
                var newBounds = annotation.bounds
                newBounds.origin.x = dragStartBounds.origin.x + deltaX
                newBounds.origin.y = dragStartBounds.origin.y + deltaY
                annotation.bounds = newBounds
                forceRedraw(pdfView: pdfView, page: page)
                drawSelectionFrame()
            }
            return
        }

        if isResizingText, let page = dragStartPage, let annotationID = dragAnnotationID {
            let deltaX = (location.x - dragStartViewPoint.x) / max(pdfView.scaleFactor, 0.001)
            let deltaY = (location.y - dragStartViewPoint.y) / max(pdfView.scaleFactor, 0.001)

            if let annotation = findTextAnnotation(by: annotationID) {
                var newBounds = dragStartBounds
                switch resizeHandleIndex {
                case 0: // top-left
                    newBounds.origin.x += deltaX
                    newBounds.size.width -= deltaX
                    newBounds.origin.y += deltaY
                    newBounds.size.height -= deltaY
                case 1: // top-center
                    newBounds.origin.y += deltaY
                    newBounds.size.height -= deltaY
                case 2: // top-right
                    newBounds.size.width += deltaX
                    newBounds.origin.y += deltaY
                    newBounds.size.height -= deltaY
                case 3: // middle-left
                    newBounds.origin.x += deltaX
                    newBounds.size.width -= deltaX
                case 4: // middle-right
                    newBounds.size.width += deltaX
                case 5: // bottom-left
                    newBounds.origin.x += deltaX
                    newBounds.size.width -= deltaX
                    newBounds.size.height += deltaY
                case 6: // bottom-center
                    newBounds.size.height += deltaY
                case 7: // bottom-right
                    newBounds.size.width += deltaX
                    newBounds.size.height += deltaY
                default:
                    break
                }
                newBounds.size.width = max(20, newBounds.size.width)
                newBounds.size.height = max(20, newBounds.size.height)
                annotation.bounds = newBounds
                forceRedraw(pdfView: pdfView, page: page)
                drawSelectionFrame()
            }
            return
        }

        guard isDrawingEnabled else {
            super.mouseDragged(with: event)
            return
        }

        if isEraserSelected {
            erase(at: location)
            return
        }

        guard let path = currentPath,
              let page = currentPage else {
            super.mouseDragged(with: event)
            return
        }

        path.line(to: location)
        currentShapeLayer?.path = path.cgPath

        let pagePoint = pdfView.convert(location, to: page)
        pagePoints.append(pagePoint)
    }

    override func mouseUp(with event: NSEvent) {
        if isDrawingTextBox {
            isDrawingTextBox = false
            removeTextBoxPreview()

            guard let pdfView = pdfView,
                  let page = textBoxStartPage else { return }

            let location = pdfView.convert(event.locationInWindow, from: nil)
            let viewRect = NSRect(
                x: min(textBoxStartViewPoint.x, location.x),
                y: min(textBoxStartViewPoint.y, location.y),
                width: abs(location.x - textBoxStartViewPoint.x),
                height: abs(location.y - textBoxStartViewPoint.y)
            )

            guard viewRect.width >= 4, viewRect.height >= 4 else { return }

            let pageRect = pdfView.convert(viewRect, to: page)
            onTextBoxDrawn?(page, pageRect)
            syncTextLayers()
            textBoxStartPage = nil
            return
        }

        if isDraggingText {
            isDraggingText = false
            if let id = dragAnnotationID {
                onTextMoved?(id)
            }
            dragAnnotationID = nil
            dragStartPage = nil
            syncTextLayers()
            return
        }

        if isResizingText {
            isResizingText = false
            resizeHandleIndex = -1
            if let id = dragAnnotationID {
                onTextResized?(id)
            }
            dragAnnotationID = nil
            dragStartPage = nil
            syncTextLayers()
            return
        }

        guard isDrawingEnabled else {
            super.mouseUp(with: event)
            return
        }

        if isEraserSelected {
            return
        }

        defer {
            currentShapeLayer?.removeFromSuperlayer()
            currentShapeLayer = nil
            currentPath = nil
            currentPage = nil
            pagePoints.removeAll()
        }

        guard let page = currentPage, pagePoints.count >= 2, let tool = activePenTool else { return }

        let annotation = createInkAnnotation(for: page, points: pagePoints, tool: tool)
        page.addAnnotation(annotation)
        onAnnotationChanged?()
    }

    // MARK: - Text Box Preview

    private func updateTextBoxPreview(rect: NSRect) {
        if textBoxPreviewLayer == nil {
            let layer = CAShapeLayer()
            layer.fillColor = NSColor.clear.cgColor
            layer.strokeColor = NSColor.systemBlue.cgColor
            layer.lineWidth = 1.5
            layer.lineDashPattern = [4, 3]
            self.layer?.addSublayer(layer)
            textBoxPreviewLayer = layer
        }
        textBoxPreviewLayer?.path = CGPath(rect: rect, transform: nil)
    }

    private func removeTextBoxPreview() {
        textBoxPreviewLayer?.removeFromSuperlayer()
        textBoxPreviewLayer = nil
    }

    // MARK: - Selection Frame

    private func drawSelectionFrame() {
        removeSelectionFrame()
        guard let pdfView = pdfView,
              let selectedID = selectedTextID,
              let annotation = findTextAnnotation(by: selectedID) else { return }

        guard let page = pageFor(annotation: annotation) else { return }
        let viewBounds = pdfView.convert(annotation.bounds, from: page)

        let container = CAShapeLayer()
        container.frame = bounds

        let border = CAShapeLayer()
        border.path = CGPath(rect: viewBounds, transform: nil)
        border.fillColor = NSColor.clear.cgColor
        border.strokeColor = NSColor.systemBlue.cgColor
        border.lineWidth = 1.5
        border.lineDashPattern = [4, 3]
        container.addSublayer(border)

        for handleRect in handleBoundsFor(viewBounds) {
            let handle = CAShapeLayer()
            handle.path = CGPath(rect: handleRect, transform: nil)
            handle.fillColor = NSColor.systemBlue.cgColor
            handle.strokeColor = NSColor.white.cgColor
            handle.lineWidth = 1
            container.addSublayer(handle)
        }

        layer?.addSublayer(container)
        selectionLayer = container
    }

    private func removeSelectionFrame() {
        selectionLayer?.removeFromSuperlayer()
        selectionLayer = nil
    }

    private func handleBoundsFor(_ bounds: NSRect) -> [NSRect] {
        let size: CGFloat = 8
        let half = size / 2
        let x = bounds.minX
        let y = bounds.minY
        let mx = bounds.midX
        let my = bounds.midY
        let maxX = bounds.maxX
        let maxY = bounds.maxY
        return [
            NSRect(x: x - half, y: maxY - half, width: size, height: size),
            NSRect(x: mx - half, y: maxY - half, width: size, height: size),
            NSRect(x: maxX - half, y: maxY - half, width: size, height: size),
            NSRect(x: x - half, y: my - half, width: size, height: size),
            NSRect(x: maxX - half, y: my - half, width: size, height: size),
            NSRect(x: x - half, y: y - half, width: size, height: size),
            NSRect(x: mx - half, y: y - half, width: size, height: size),
            NSRect(x: maxX - half, y: y - half, width: size, height: size)
        ]
    }

    private func hitTestTextAnnotation(at viewPoint: NSPoint) -> (annotation: PDFAnnotation, page: PDFPage, id: UUID)? {
        guard let pdfView = pdfView, let document = pdfView.document else { return nil }
        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            for annotation in page.annotations.reversed() {
                guard annotation.type == "FreeText",
                      let userName = annotation.userName,
                      let id = UUID(uuidString: userName.replacingOccurrences(of: "text:", with: "")) else { continue }
                let viewBounds = pdfView.convert(annotation.bounds, from: page)
                if viewBounds.insetBy(dx: -8, dy: -8).contains(viewPoint) {
                    return (annotation, page, id)
                }
            }
        }
        return nil
    }

    private func findTextAnnotation(by id: UUID) -> PDFAnnotation? {
        guard let pdfView = pdfView, let document = pdfView.document else { return nil }
        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            if let annotation = page.annotations.first(where: {
                $0.type == "FreeText" && $0.userName == "text:\(id)"
            }) {
                return annotation
            }
        }
        return nil
    }

    private func pageFor(annotation: PDFAnnotation) -> PDFPage? {
        guard let pdfView = pdfView, let document = pdfView.document else { return nil }
        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            if page.annotations.contains(where: { $0 === annotation }) {
                return page
            }
        }
        return nil
    }

    // MARK: - Create Ink Annotation

    private func createInkAnnotation(for page: PDFPage, points: [NSPoint], tool: PenTool) -> PDFAnnotation {
        guard let first = points.first else {
            return PDFAnnotation(bounds: .zero, forType: .ink, withProperties: nil)
        }

        let path = NSBezierPath()
        path.move(to: first)
        for point in points.dropFirst() {
            path.line(to: point)
        }

        var bounds = path.bounds
        bounds = bounds.insetBy(dx: -5, dy: -5)

        let annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        if tool.style == .marker {
            annotation.color = tool.nsColor.withAlphaComponent(0.35)
        } else {
            annotation.color = tool.nsColor
        }
        annotation.border = PDFBorder()
        annotation.border?.lineWidth = tool.width
        let strokeID = UUID()
        annotation.userName = "ink:\(strokeID):\(tool.style.rawValue)"

        let translation = AffineTransform(translationByX: -bounds.origin.x, byY: -bounds.origin.y)
        let transformedPath = path.copy() as! NSBezierPath
        transformedPath.transform(using: translation)

        let sel = NSSelectorFromString("addBezierPath:")
        if annotation.responds(to: sel) {
            annotation.perform(sel, with: transformedPath)
        } else {
            annotation.setValue([transformedPath], forKey: "paths")
        }

        return annotation
    }

    // MARK: - Eraser

    private func erase(at point: NSPoint) {
        guard let pdfView = pdfView, let document = pdfView.document else { return }

        let screenRadius: CGFloat = 12
        let eraseRectInView = NSRect(
            x: point.x - screenRadius,
            y: point.y - screenRadius,
            width: screenRadius * 2,
            height: screenRadius * 2
        )

        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            let pageBoundsInView = pdfView.convert(page.bounds(for: pdfView.displayBox), from: page)
            guard pageBoundsInView.intersects(eraseRectInView) else { continue }

            let pagePoint = pdfView.convert(point, to: page)
            let radius = screenRadius / max(pdfView.scaleFactor, 0.01)

            switch eraserMode {
            case .object:
                eraseObject(at: pagePoint, radius: radius, on: page)
            case .pixel:
                erasePixel(at: pagePoint, radius: radius, on: page)
            }
        }
    }

    private func eraseObject(at pagePoint: NSPoint, radius: CGFloat, on page: PDFPage) {
        let eraseRect = NSRect(
            x: pagePoint.x - radius,
            y: pagePoint.y - radius,
            width: radius * 2,
            height: radius * 2
        )

        let annotationsToRemove = page.annotations.filter { annotation in
            let type = annotation.type ?? ""
            let isInk = type.contains("Ink") || type.contains("INK") || type.contains("ink")
            return isInk && annotation.bounds.intersects(eraseRect)
        }

        for annotation in annotationsToRemove {
            page.removeAnnotation(annotation)
        }

        forceRedraw(pdfView: pdfView, page: page)
        onAnnotationChanged?()
    }

    private func erasePixel(at pagePoint: NSPoint, radius: CGFloat, on page: PDFPage) {
        let eraseRect = NSRect(
            x: pagePoint.x - radius,
            y: pagePoint.y - radius,
            width: radius * 2,
            height: radius * 2
        )

        let inkAnnotations = page.annotations.filter { annotation in
            let type = annotation.type ?? ""
            let isInk = type.contains("Ink") || type.contains("INK") || type.contains("ink")
            return isInk && annotation.bounds.intersects(eraseRect)
        }

        for annotation in inkAnnotations {
            guard let paths = annotation.value(forKey: "paths") as? [NSBezierPath] else { continue }

            let styleRaw = annotation.userName?.components(separatedBy: ":").last ?? "pen"

            let localCenter = NSPoint(
                x: pagePoint.x - annotation.bounds.origin.x,
                y: pagePoint.y - annotation.bounds.origin.y
            )

            var newPaths: [NSBezierPath] = []
            for originalPath in paths {
                let trimmed = trimmedPath(originalPath, excludingCircleAt: localCenter, radius: radius)
                if !trimmed.isEmpty {
                    newPaths.append(trimmed)
                }
            }

            page.removeAnnotation(annotation)

            guard !newPaths.isEmpty else { continue }

            let unionBounds = newPaths.reduce(NSRect.zero) { rect, path in
                rect.union(path.bounds)
            }.insetBy(dx: -5, dy: -5)

            let newAnnotation = PDFAnnotation(
                bounds: NSRect(
                    x: annotation.bounds.origin.x + unionBounds.origin.x,
                    y: annotation.bounds.origin.y + unionBounds.origin.y,
                    width: unionBounds.width,
                    height: unionBounds.height
                ),
                forType: .ink,
                withProperties: nil
            )
            newAnnotation.color = annotation.color
            newAnnotation.border = annotation.border
            let newStrokeID = UUID()
            newAnnotation.userName = "ink:\(newStrokeID):\(styleRaw)"

            let translation = AffineTransform(translationByX: -unionBounds.origin.x, byY: -unionBounds.origin.y)
            let finalPaths = newPaths.map { p -> NSBezierPath in
                let cp = p.copy() as! NSBezierPath
                cp.transform(using: translation)
                return cp
            }

            let sel = NSSelectorFromString("addBezierPath:")
            if newAnnotation.responds(to: sel) {
                for p in finalPaths {
                    newAnnotation.perform(sel, with: p)
                }
            } else {
                newAnnotation.setValue(finalPaths, forKey: "paths")
            }
            page.addAnnotation(newAnnotation)
        }

        forceRedraw(pdfView: pdfView, page: page)
        onAnnotationChanged?()
    }

    private func trimmedPath(_ path: NSBezierPath, excludingCircleAt center: NSPoint, radius: CGFloat) -> NSBezierPath {
        let result = NSBezierPath()
        var currentPoint = NSPoint.zero
        var hasCurrentPoint = false
        var lastKeptPoint: NSPoint?

        var points = [NSPoint](repeating: .zero, count: 3)
        for i in 0..<path.elementCount {
            let type = path.element(at: i, associatedPoints: &points)
            switch type {
            case .moveTo:
                currentPoint = points[0]
                hasCurrentPoint = true
                lastKeptPoint = nil
            case .lineTo:
                let next = points[0]
                guard hasCurrentPoint else { continue }
                let segments = clipSegment(from: currentPoint, to: next, center: center, radius: radius)
                for seg in segments {
                    if let last = lastKeptPoint, last.equalTo(seg.start) {
                        result.line(to: seg.end)
                    } else {
                        result.move(to: seg.start)
                        result.line(to: seg.end)
                    }
                    lastKeptPoint = seg.end
                }
                currentPoint = next
            case .curveTo, .cubicCurveTo:
                let cp1 = points[0]
                let cp2 = points[1]
                let end = points[2]
                let samples = sampleCubicBezier(p0: currentPoint, p1: cp1, p2: cp2, p3: end, segments: 8)
                for j in 0..<(samples.count - 1) {
                    let segments = clipSegment(from: samples[j], to: samples[j+1], center: center, radius: radius)
                    for seg in segments {
                        if let last = lastKeptPoint, last.equalTo(seg.start) {
                            result.line(to: seg.end)
                        } else {
                            result.move(to: seg.start)
                            result.line(to: seg.end)
                        }
                        lastKeptPoint = seg.end
                    }
                }
                currentPoint = end
            case .quadraticCurveTo:
                let cp = points[0]
                let endPt = points[1]
                let samples = sampleQuadraticBezier(p0: currentPoint, p1: cp, p2: endPt, segments: 6)
                for j in 0..<(samples.count - 1) {
                    let segments = clipSegment(from: samples[j], to: samples[j+1], center: center, radius: radius)
                    for seg in segments {
                        if let last = lastKeptPoint, last.equalTo(seg.start) {
                            result.line(to: seg.end)
                        } else {
                            result.move(to: seg.start)
                            result.line(to: seg.end)
                        }
                        lastKeptPoint = seg.end
                    }
                }
                currentPoint = endPt
            case .closePath:
                break
            @unknown default:
                break
            }
        }

        return result
    }

    private func forceRedraw(pdfView: PDFView?, page: PDFPage) {
        guard let pdfView = pdfView else { return }
        page.displaysAnnotations = false
        page.displaysAnnotations = true
        pdfView.setNeedsDisplay(pdfView.bounds)
        if let documentView = pdfView.documentView {
            documentView.setNeedsDisplay(documentView.bounds)
            documentView.display()
        }
        DispatchQueue.main.async {
            let scale = pdfView.scaleFactor
            pdfView.scaleFactor = scale * 1.00001
            pdfView.scaleFactor = scale
        }
    }

    private func clipSegment(from p1: NSPoint, to p2: NSPoint, center: NSPoint, radius: CGFloat) -> [(start: NSPoint, end: NSPoint)] {
        let d1 = hypot(p1.x - center.x, p1.y - center.y)
        let d2 = hypot(p2.x - center.x, p2.y - center.y)

        if d1 >= radius && d2 >= radius {
            return [(p1, p2)]
        }
        if d1 <= radius && d2 <= radius {
            return []
        }

        let dx = p2.x - p1.x
        let dy = p2.y - p1.y
        let a = dx*dx + dy*dy

        if a == 0 {
            return hypot(p1.x - center.x, p1.y - center.y) >= radius ? [(p1, p2)] : []
        }

        let b = 2 * (dx * (p1.x - center.x) + dy * (p1.y - center.y))
        let c = (p1.x - center.x)*(p1.x - center.x) + (p1.y - center.y)*(p1.y - center.y) - radius*radius

        let discriminant = b*b - 4*a*c
        guard discriminant >= 0 else { return [] }

        let sqrtD = sqrt(discriminant)
        let t1 = (-b - sqrtD) / (2*a)
        let t2 = (-b + sqrtD) / (2*a)

        var intersections: [CGFloat] = []
        if t1 > 0.001 && t1 < 0.999 { intersections.append(t1) }
        if t2 > 0.001 && t2 < 0.999 { intersections.append(t2) }
        intersections.sort()

        let pts = [p1] + intersections.map { NSPoint(x: p1.x + dx * $0, y: p1.y + dy * $0) } + [p2]
        var segments: [(NSPoint, NSPoint)] = []
        for i in 0..<(pts.count - 1) {
            let mid = NSPoint(x: (pts[i].x + pts[i+1].x)/2, y: (pts[i].y + pts[i+1].y)/2)
            if hypot(mid.x - center.x, mid.y - center.y) >= radius {
                segments.append((pts[i], pts[i+1]))
            }
        }
        return segments
    }

    private func sampleCubicBezier(p0: NSPoint, p1: NSPoint, p2: NSPoint, p3: NSPoint, segments: Int) -> [NSPoint] {
        var result: [NSPoint] = []
        for i in 0...segments {
            let t = Double(i) / Double(segments)
            let mt = 1 - t
            let mt2 = mt * mt
            let mt3 = mt2 * mt
            let t2 = t * t
            let t3 = t2 * t
            let x = mt3 * Double(p0.x) + 3 * mt2 * t * Double(p1.x) + 3 * mt * t2 * Double(p2.x) + t3 * Double(p3.x)
            let y = mt3 * Double(p0.y) + 3 * mt2 * t * Double(p1.y) + 3 * mt * t2 * Double(p2.y) + t3 * Double(p3.y)
            result.append(NSPoint(x: x, y: y))
        }
        return result
    }

    private func sampleQuadraticBezier(p0: NSPoint, p1: NSPoint, p2: NSPoint, segments: Int) -> [NSPoint] {
        var result: [NSPoint] = []
        for i in 0...segments {
            let t = Double(i) / Double(segments)
            let mt = 1 - t
            let mt2 = mt * mt
            let t2 = t * t
            let x = mt2 * Double(p0.x) + 2 * mt * t * Double(p1.x) + t2 * Double(p2.x)
            let y = mt2 * Double(p0.y) + 2 * mt * t * Double(p1.y) + t2 * Double(p2.y)
            result.append(NSPoint(x: x, y: y))
        }
        return result
    }
}
