import SwiftUI
import PDFKit

struct OutlineView: View {
    let outlineRoot: PDFOutline?
    let pdfView: PDFView?

    var body: some View {
        Group {
            if let root = outlineRoot, root.numberOfChildren > 0 {
                List {
                    outlineRows(for: root)
                }
                .listStyle(.sidebar)
            } else {
                emptyState("暂无目录")
            }
        }
    }

    @ViewBuilder
    private func outlineRows(for parent: PDFOutline) -> some View {
        ForEach(0..<parent.numberOfChildren, id: \.self) { index in
            if let child = parent.child(at: index) {
                OutlineRow(outline: child, pdfView: pdfView)
            }
        }
    }
}

struct OutlineRow: View {
    let outline: PDFOutline
    let pdfView: PDFView?

    var body: some View {
        if outline.numberOfChildren > 0 {
            DisclosureGroup(
                isExpanded: .constant(true)
            ) {
                ForEach(0..<outline.numberOfChildren, id: \.self) { index in
                    if let child = outline.child(at: index) {
                        OutlineRow(outline: child, pdfView: pdfView)
                            .padding(.leading, 8)
                    }
                }
            } label: {
                Button(action: jump) {
                    Text(outline.label ?? "Untitled")
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
        } else {
            Button(action: jump) {
                Text(outline.label ?? "Untitled")
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
        }
    }

    private func jump() {
        guard let pdfView = pdfView,
              let destination = outline.destination else { return }
        pdfView.go(to: destination)
    }
}

private func emptyState(_ text: String) -> some View {
    VStack {
        Spacer()
        Text(text)
            .foregroundColor(.secondary)
        Spacer()
    }
}
