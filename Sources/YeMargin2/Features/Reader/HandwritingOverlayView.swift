import SwiftUI
import PDFKit
import QuartzCore

// MARK: - HandwritingOverlayView (NSView)
class HandwritingOverlayView: NSView {
    weak var pdfView: PDFView?
    var activePenTool: PenTool?
    var eraserMode: EraserMode = .object
    var isDrawingEnabled: Bool = false
    var isEraserSelected: Bool = false
    var onAnnotationChanged: (() -> Void)?

    private var currentPath: NSBezierPath?
    private var currentShapeLayer: CAShapeLayer?
    private var currentPage: PDFPage?
    private var pagePoints: [NSPoint] = []

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard isDrawingEnabled, let pdfView = pdfView else {
            super.mouseDown(with: event)
            return
        }

        let location = pdfView.convert(event.locationInWindow, from: nil)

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
        guard isDrawingEnabled, let pdfView = pdfView else {
            super.mouseDragged(with: event)
            return
        }

        let location = pdfView.convert(event.locationInWindow, from: nil)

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

        // Use the native macOS API addBezierPath: instead of KVC for proper registration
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

        print("[Eraser Object] pagePoint=\(pagePoint), radius=\(radius), eraseRect=\(eraseRect)")
        print("[Eraser Object] removing \(annotationsToRemove.count) of \(page.annotations.count) annotations")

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

            // Preserve style from userName before removal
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

            // Recompute bounds from remaining paths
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
            documentView.display() // force synchronous re-render
        }
        // Nuclear option: nudge scale to force full re-render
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
