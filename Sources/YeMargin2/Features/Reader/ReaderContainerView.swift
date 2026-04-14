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

struct ReaderContainerView: View {
    let record: PDFDocumentRecord

    @Environment(\.modelContext) private var modelContext
    @State private var pdfDocument: PDFDocument?
    @State private var selectedTab: SidebarTab = .outline
    @State private var pdfView: PDFView?

    var body: some View {
        NavigationSplitView {
            sidebar
                .frame(minWidth: 220, idealWidth: 260)
        } detail: {
            Group {
                if let document = pdfDocument {
                    PDFKitView(document: document, pdfView: $pdfView)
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
        }
        .onAppear {
            loadDocument()
            updateLastOpened()
        }
        .onChange(of: record) { _, _ in
            loadDocument()
            updateLastOpened()
        }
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
        pdfDocument = record.loadPDFDocument()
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
            page.addAnnotation(annotation)
        }

        pdfView.clearSelection()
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
    }
}
