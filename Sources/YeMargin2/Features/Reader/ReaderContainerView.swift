import SwiftUI
import PDFKit

enum SidebarTab: String, CaseIterable, Identifiable {
    case outline = "目录"
    case thumbnails = "缩略图"
    case search = "搜索"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .outline: return "list.bullet.rectangle"
        case .thumbnails: return "square.grid.2x2"
        case .search: return "magnifyingglass"
        }
    }
}

enum HighlightColor: String, CaseIterable {
    case yellow = "黄色"
    case green = "绿色"
    case blue = "蓝色"
    case red = "红色"
    case purple = "紫色"

    var nsColor: NSColor {
        switch self {
        case .yellow: return NSColor.systemYellow.withAlphaComponent(0.4)
        case .green:  return NSColor.systemGreen.withAlphaComponent(0.3)
        case .blue:   return NSColor.systemBlue.withAlphaComponent(0.3)
        case .red:    return NSColor.systemRed.withAlphaComponent(0.3)
        case .purple: return NSColor.systemPurple.withAlphaComponent(0.3)
        }
    }

    var swiftUIColor: Color {
        switch self {
        case .yellow: return .yellow
        case .green:  return .green
        case .blue:   return .blue
        case .red:    return .red
        case .purple: return .purple
        }
    }
}

enum ReaderToolMode {
    case reading
    case handwriting
    case text
}

struct ReaderContainerView: View {
    let record: PDFDocumentRecord

    @Environment(\.modelContext) private var modelContext
    @StateObject private var penToolManager = PenToolManager.shared
    @State private var pdfDocument: PDFDocument?
    @State private var selectedTab: SidebarTab = .outline
    @State private var pdfView: PDFView?
    @State private var toolMode: ReaderToolMode = .reading
    @State private var isEraserSelected: Bool = false
    @State private var showPenToolEditor: Bool = false
    @State private var persistWorkItem: DispatchWorkItem? = nil
    @State private var selectedTextID: UUID? = nil

    var body: some View {
        NavigationSplitView {
            sidebar
                .frame(minWidth: 220, idealWidth: 260)
        } detail: {
            Group {
                if let document = pdfDocument {
                    PDFKitView(
                        document: document,
                        pdfView: $pdfView,
                        activePenTool: penToolManager.selectedTool,
                        isEraserSelected: isEraserSelected,
                        eraserMode: penToolManager.eraserMode,
                        isDrawingEnabled: toolMode == .handwriting,
                        isTextMode: toolMode == .text,
                        selectedTextID: selectedTextID,
                        onAnnotationChanged: {
                            persistAnnotations()
                        },
                        onTextBoxDrawn: { page, rect in
                            let annotation = PDFAnnotation(bounds: rect, forType: .freeText, withProperties: nil)
                            annotation.contents = ""
                            annotation.font = NSFont.systemFont(ofSize: 16)
                            annotation.fontColor = .black
                            annotation.interiorColor = .clear
                            annotation.color = .clear
                            annotation.setValue(true, forKey: "hidden")
                            let textID = UUID()
                            annotation.userName = "text:\(textID)"
                            page.addAnnotation(annotation)
                            persistAnnotations(force: true)
                            DispatchQueue.main.async {
                                if let pdfView = pdfView,
                                   let overlay = pdfView.superview?.subviews.first(where: { $0 is HandwritingOverlayView }) as? HandwritingOverlayView {
                                    overlay.syncTextLayers()
                                    overlay.beginEditingAnnotation(annotation, on: page)
                                    if let id = UUID(uuidString: annotation.userName?.replacingOccurrences(of: "text:", with: "") ?? "") {
                                        selectedTextID = id
                                        overlay.updateSelection()
                                    }
                                }
                            }
                        },
                        onTextSelected: { id in
                            selectedTextID = id
                        },
                        onTextMoved: { _ in
                            persistAnnotations(force: true)
                        },
                        onTextResized: { _ in
                            persistAnnotations(force: true)
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .navigationTitle(record.title)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("模式", selection: $toolMode) {
                    Text("阅读").tag(ReaderToolMode.reading)
                    Text("手写").tag(ReaderToolMode.handwriting)
                    Text("文本").tag(ReaderToolMode.text)
                }
                .pickerStyle(.segmented)
                .frame(width: 120)

                Divider()
                    .frame(height: 20)

                switch toolMode {
                case .reading:
                    readingTools
                case .handwriting:
                    handwritingTools
                case .text:
                    textTools
                }
            }
        }
        .onAppear {
            loadDocument()
            updateLastOpened()
        }
        .onChange(of: record) { _, _ in
            loadDocument()
            updateLastOpened()
        }
        .onDisappear {
            persistWorkItem?.cancel()
            persistAnnotations(force: true)
            selectedTextID = nil
        }
        .sheet(isPresented: $showPenToolEditor) {
            PenToolEditorSheet { tool in
                penToolManager.addTool(tool)
            }
        }
        .onChange(of: toolMode) { _, _ in
            persistWorkItem?.cancel()
            persistAnnotations(force: true)
            selectedTextID = nil
        }
    }

    @ViewBuilder
    private var readingTools: some View {
        Text("高亮")
            .font(.caption)
            .foregroundColor(.secondary)

        ForEach(HighlightColor.allCases, id: \.self) { color in
            Button {
                addHighlight(color: color)
            } label: {
                Circle()
                    .fill(color.swiftUIColor)
                    .frame(width: 18, height: 18)
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help("高亮为\(color.rawValue)")
        }

        Divider()
            .frame(height: 20)

        Button {
            removeHighlight()
        } label: {
            Image(systemName: "eraser")
        }
        .buttonStyle(.bordered)
        .help("清除选中区域的高亮")
    }

    @ViewBuilder
    private var handwritingTools: some View {
        Text("笔盒")
            .font(.caption)
            .foregroundColor(.secondary)

        ForEach(penToolManager.tools) { tool in
            Button {
                isEraserSelected = false
                penToolManager.selectedToolID = tool.id
            } label: {
                Image(systemName: tool.displayIcon)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 28)
                    .foregroundColor(tool.color)
                    .background(
                        Circle()
                            .fill(!isEraserSelected && penToolManager.selectedToolID == tool.id ? Color.accentColor.opacity(0.2) : Color.clear)
                    )
                    .overlay(
                        Circle()
                            .stroke(!isEraserSelected && penToolManager.selectedToolID == tool.id ? Color.accentColor : Color.primary.opacity(0.2), lineWidth: !isEraserSelected && penToolManager.selectedToolID == tool.id ? 2 : 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tool.name)
        }

        Button {
            showPenToolEditor = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .medium))
                .frame(width: 28, height: 28)
                .foregroundColor(.primary)
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("添加工具")

        Divider()
            .frame(height: 20)

        Button {
            isEraserSelected = true
        } label: {
            Image(systemName: "eraser")
                .font(.system(size: 14, weight: .medium))
                .frame(width: 28, height: 28)
                .foregroundColor(.primary)
                .background(
                    Circle()
                        .fill(isEraserSelected ? Color.accentColor.opacity(0.2) : Color.clear)
                )
                .overlay(
                    Circle()
                        .stroke(isEraserSelected ? Color.accentColor : Color.primary.opacity(0.2), lineWidth: isEraserSelected ? 2 : 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("橡皮擦")

        if isEraserSelected {
            Picker("橡皮擦模式", selection: $penToolManager.eraserMode) {
                ForEach(EraserMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 120)
        }
    }

    @ViewBuilder
    private var textTools: some View {
        Text("拖拽页面画出文本框")
            .font(.caption)
            .foregroundColor(.secondary)
    }

    @ViewBuilder
    private var sidebar: some View {
        if let document = pdfDocument {
            VStack(spacing: 0) {
                Picker("导航", selection: $selectedTab) {
                    ForEach(SidebarTab.allCases) { tab in
                        Label(tab.rawValue, systemImage: tab.icon)
                            .tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding()

                Divider()

                switch selectedTab {
                case .outline:
                    OutlineView(outlineRoot: document.outlineRoot, pdfView: pdfView)
                case .thumbnails:
                    ThumbnailView(document: document, pdfView: pdfView)
                case .search:
                    SearchView(document: document, pdfView: pdfView)
                }
            }
        } else {
            VStack {
                Spacer()
                Text("加载中...")
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
    }

    private func loadDocument() {
        let doc = record.loadPDFDocument()

        // Clear any existing annotations from the PDF and migrate old highlights to SwiftData
        if let document = doc {
            for i in 0..<document.pageCount {
                guard let page = document.page(at: i) else { continue }

                let inkAnnotations = page.annotations.filter { $0.type?.contains("Ink") == true }
                inkAnnotations.forEach { page.removeAnnotation($0) }

                let highlightAnnotations = page.annotations.filter { $0.type == "Highlight" }
                for annotation in highlightAnnotations {
                    migrateHighlightToSwiftData(annotation, pageIndex: i)
                    page.removeAnnotation(annotation)
                }

                let textAnnotations = page.annotations.filter { $0.type == "FreeText" }
                textAnnotations.forEach { page.removeAnnotation($0) }
            }
            try? modelContext.save()
        }

        pdfDocument = doc
        rebuildAnnotations()
    }

    private func migrateHighlightToSwiftData(_ annotation: PDFAnnotation, pageIndex: Int) {
        let bounds = annotation.bounds
        let payload = HighlightAnnotationPayload(
            boundsX: bounds.origin.x,
            boundsY: bounds.origin.y,
            boundsWidth: bounds.width,
            boundsHeight: bounds.height,
            colorHex: annotation.color.hexString
        )
        guard let data = try? JSONEncoder().encode(payload) else { return }

        let newAnnotation = DocumentAnnotation(
            pageIndex: pageIndex,
            type: "highlight",
            payloadData: data,
            document: record
        )
        modelContext.insert(newAnnotation)
    }

    private func rebuildAnnotations() {
        guard let document = pdfDocument else { return }

        let records = record.annotations ?? []

        for annotationRecord in records {
            guard let page = document.page(at: annotationRecord.pageIndex) else { continue }

            switch annotationRecord.type {
            case "ink":
                guard let payload = try? JSONDecoder().decode(InkAnnotationPayload.self, from: annotationRecord.payloadData) else { continue }
                let annotation = createInkAnnotation(from: payload)
                page.addAnnotation(annotation)
            case "highlight":
                guard let payload = try? JSONDecoder().decode(HighlightAnnotationPayload.self, from: annotationRecord.payloadData) else { continue }
                let annotation = createHighlightAnnotation(from: payload)
                page.addAnnotation(annotation)
            case "text":
                guard let payload = try? JSONDecoder().decode(TextAnnotationPayload.self, from: annotationRecord.payloadData) else { continue }
                let annotation = createTextAnnotation(from: payload)
                page.addAnnotation(annotation)
            default:
                break
            }
        }
    }

    private func createHighlightAnnotation(from payload: HighlightAnnotationPayload) -> PDFAnnotation {
        let bounds = NSRect(
            x: payload.boundsX,
            y: payload.boundsY,
            width: payload.boundsWidth,
            height: payload.boundsHeight
        )
        let annotation = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
        annotation.color = NSColor(hex: payload.colorHex) ?? .yellow
        let highlightID = UUID()
        annotation.userName = "highlight:\(highlightID)"
        return annotation
    }

    private func createTextAnnotation(from payload: TextAnnotationPayload) -> PDFAnnotation {
        let bounds = NSRect(
            x: payload.boundsX,
            y: payload.boundsY,
            width: payload.boundsWidth,
            height: payload.boundsHeight
        )
        let annotation = PDFAnnotation(bounds: bounds, forType: .freeText, withProperties: nil)
        annotation.contents = payload.content
        annotation.font = NSFont.systemFont(ofSize: payload.fontSize)
        annotation.fontColor = NSColor(hex: payload.colorHex) ?? .black
        annotation.interiorColor = .clear
        annotation.color = .clear
        annotation.setValue(true, forKey: "hidden")
        annotation.userName = "text:\(payload.textID)"
        return annotation
    }

    private func findTextAnnotation(by id: UUID) -> PDFAnnotation? {
        guard let document = pdfDocument else { return nil }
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

    private func createInkAnnotation(from payload: InkAnnotationPayload) -> PDFAnnotation {
        let path = NSBezierPath()
        if let first = payload.points.first {
            path.move(to: first.cgPoint)
            for point in payload.points.dropFirst() {
                path.line(to: point.cgPoint)
            }
        }

        var bounds = path.bounds
        bounds = bounds.insetBy(dx: -5, dy: -5)

        let annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        var color = NSColor(hex: payload.colorHex) ?? .black
        if payload.isMarker {
            color = color.withAlphaComponent(0.35)
        }
        annotation.color = color
        annotation.border = PDFBorder()
        annotation.border?.lineWidth = payload.lineWidth
        annotation.userName = "ink:\(payload.strokeID):\(payload.isMarker ? "marker" : "pen")"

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

    private func persistAnnotations(force: Bool = false) {
        guard let document = pdfDocument else { return }

        persistWorkItem?.cancel()
        let context = modelContext
        let currentRecord = record
        let workItem = DispatchWorkItem {
            var existingAnnotations = currentRecord.annotations ?? []
            var updatedIDs: Set<UUID> = []

            for i in 0..<document.pageCount {
                guard let page = document.page(at: i) else { continue }

                // MARK: - Ink annotations
                let inkAnnotations = page.annotations.filter { $0.type?.contains("Ink") == true }
                for annotation in inkAnnotations {
                    guard let paths = annotation.value(forKey: "paths") as? [NSBezierPath],
                          let userName = annotation.userName else { continue }

                    let parts = userName.components(separatedBy: ":")
                    guard parts.count >= 3,
                          let strokeID = UUID(uuidString: parts[1]) else { continue }

                    let styleRaw = parts[2]
                    let isMarker = styleRaw == "marker"
                    let pageOffset = annotation.bounds.origin

                    var points: [InkPoint] = []
                    for path in paths {
                        var currentPoint = NSPoint.zero
                        var pointBuffer = [NSPoint](repeating: .zero, count: 3)
                        for j in 0..<path.elementCount {
                            let type = path.element(at: j, associatedPoints: &pointBuffer)
                            switch type {
                            case .moveTo:
                                currentPoint = pointBuffer[0]
                                points.append(InkPoint(NSPoint(
                                    x: currentPoint.x + pageOffset.x,
                                    y: currentPoint.y + pageOffset.y
                                )))
                            case .lineTo:
                                currentPoint = pointBuffer[0]
                                points.append(InkPoint(NSPoint(
                                    x: currentPoint.x + pageOffset.x,
                                    y: currentPoint.y + pageOffset.y
                                )))
                            case .curveTo, .cubicCurveTo:
                                currentPoint = pointBuffer[2]
                                points.append(InkPoint(NSPoint(
                                    x: currentPoint.x + pageOffset.x,
                                    y: currentPoint.y + pageOffset.y
                                )))
                            case .quadraticCurveTo:
                                currentPoint = pointBuffer[1]
                                points.append(InkPoint(NSPoint(
                                    x: currentPoint.x + pageOffset.x,
                                    y: currentPoint.y + pageOffset.y
                                )))
                            case .closePath:
                                break
                            @unknown default:
                                break
                            }
                        }
                    }

                    var uniquePoints: [InkPoint] = []
                    for point in points {
                        if let last = uniquePoints.last, last == point { continue }
                        uniquePoints.append(point)
                    }

                    guard uniquePoints.count >= 2 else { continue }

                    let payload = InkAnnotationPayload(
                        strokeID: strokeID,
                        colorHex: annotation.color.hexString,
                        lineWidth: annotation.border?.lineWidth ?? 2,
                        isMarker: isMarker,
                        points: uniquePoints
                    )

                    if let data = try? JSONEncoder().encode(payload) {
                        if let existing = existingAnnotations.first(where: { $0.id == strokeID }) {
                            existing.pageIndex = i
                            existing.payloadData = data
                        } else {
                            let newAnnotation = DocumentAnnotation(
                                pageIndex: i,
                                type: "ink",
                                payloadData: data,
                                document: currentRecord
                            )
                            newAnnotation.id = strokeID
                            context.insert(newAnnotation)
                            existingAnnotations.append(newAnnotation)
                        }
                        updatedIDs.insert(strokeID)
                    }
                }

                // MARK: - Highlight annotations
                let highlightAnnotations = page.annotations.filter { $0.type == "Highlight" }
                for annotation in highlightAnnotations {
                    let bounds = annotation.bounds
                    let colorHex = annotation.color.hexString
                    let payload = HighlightAnnotationPayload(
                        boundsX: bounds.origin.x,
                        boundsY: bounds.origin.y,
                        boundsWidth: bounds.width,
                        boundsHeight: bounds.height,
                        colorHex: colorHex
                    )

                    let highlightID: UUID
                    if let userName = annotation.userName,
                       let idStr = userName.components(separatedBy: ":").last,
                       let parsedID = UUID(uuidString: idStr) {
                        highlightID = parsedID
                    } else {
                        highlightID = UUID()
                        annotation.userName = "highlight:\(highlightID)"
                    }

                    if let data = try? JSONEncoder().encode(payload) {
                        if let existing = existingAnnotations.first(where: { $0.id == highlightID }) {
                            existing.pageIndex = i
                            existing.payloadData = data
                        } else {
                            let newAnnotation = DocumentAnnotation(
                                pageIndex: i,
                                type: "highlight",
                                payloadData: data,
                                document: currentRecord
                            )
                            newAnnotation.id = highlightID
                            context.insert(newAnnotation)
                            existingAnnotations.append(newAnnotation)
                        }
                        updatedIDs.insert(highlightID)
                    }
                }

                // MARK: - Text annotations
                let textAnnotations = page.annotations.filter { $0.type == "FreeText" }
                for annotation in textAnnotations {
                    let bounds = annotation.bounds
                    let content = annotation.contents ?? ""
                    let fontSize = annotation.font?.pointSize ?? 16
                    let colorHex = annotation.fontColor?.hexString ?? "000000"

                    let payload = TextAnnotationPayload(
                        textID: UUID(),
                        boundsX: bounds.origin.x,
                        boundsY: bounds.origin.y,
                        boundsWidth: bounds.width,
                        boundsHeight: bounds.height,
                        content: content,
                        colorHex: colorHex,
                        fontSize: fontSize
                    )

                    let textID: UUID
                    if let userName = annotation.userName,
                       let idStr = userName.components(separatedBy: ":").last,
                       let parsedID = UUID(uuidString: idStr) {
                        textID = parsedID
                    } else {
                        textID = UUID()
                        annotation.userName = "text:\(textID)"
                    }

                    var mutablePayload = payload
                    mutablePayload = TextAnnotationPayload(
                        textID: textID,
                        boundsX: payload.boundsX,
                        boundsY: payload.boundsY,
                        boundsWidth: payload.boundsWidth,
                        boundsHeight: payload.boundsHeight,
                        content: payload.content,
                        colorHex: payload.colorHex,
                        fontSize: payload.fontSize
                    )

                    if let data = try? JSONEncoder().encode(mutablePayload) {
                        if let existing = existingAnnotations.first(where: { $0.id == textID }) {
                            existing.pageIndex = i
                            existing.payloadData = data
                        } else {
                            let newAnnotation = DocumentAnnotation(
                                pageIndex: i,
                                type: "text",
                                payloadData: data,
                                document: currentRecord
                            )
                            newAnnotation.id = textID
                            context.insert(newAnnotation)
                            existingAnnotations.append(newAnnotation)
                        }
                        updatedIDs.insert(textID)
                    }
                }
            }

            // Remove annotations that no longer exist in the PDF
            let toRemove = existingAnnotations.filter { !updatedIDs.contains($0.id) }
            for ann in toRemove {
                context.delete(ann)
                if let idx = existingAnnotations.firstIndex(where: { $0.id == ann.id }) {
                    existingAnnotations.remove(at: idx)
                }
            }

            do {
                try context.save()
            } catch {
                print("[PersistAnnotations] Failed to save: \(error)")
            }
        }

        persistWorkItem = workItem
        if force {
            workItem.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: workItem)
        }
    }

    private func updateLastOpened() {
        record.lastOpenedAt = Date()
        try? modelContext.save()
    }

    // MARK: - Highlighting

    private func addHighlight(color: HighlightColor) {
        guard let pdfView = pdfView,
              let selection = pdfView.currentSelection else { return }
        let pages = selection.pages

        for page in pages {
            let bounds = selection.bounds(for: page)
            guard !bounds.isNull else { continue }

            let annotation = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
            annotation.color = color.nsColor
            let highlightID = UUID()
            annotation.userName = "highlight:\(highlightID)"
            page.addAnnotation(annotation)
        }

        pdfView.clearSelection()
        persistAnnotations(force: true)
    }

    private func removeHighlight() {
        guard let pdfView = pdfView,
              let selection = pdfView.currentSelection else { return }
        let pages = selection.pages

        for page in pages {
            let selectionBounds = selection.bounds(for: page)
            guard !selectionBounds.isNull else { continue }

            let annotationsToRemove = page.annotations.filter { annotation in
                annotation.type == "Highlight" && annotation.bounds.intersects(selectionBounds)
            }
            annotationsToRemove.forEach { page.removeAnnotation($0) }
        }

        pdfView.clearSelection()
        persistAnnotations(force: true)
    }
}

