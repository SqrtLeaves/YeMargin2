import SwiftUI
import PDFKit

struct SearchView: View {
    let document: PDFDocument
    let pdfView: PDFView?

    @State private var query: String = ""
    @State private var results: [SearchResult] = []
    @State private var isSearching: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            searchField

            Divider()

            if isSearching {
                Spacer()
                ProgressView()
                Spacer()
            } else if results.isEmpty && !query.isEmpty {
                SearchEmptyState(text: "未找到结果")
            } else {
                List {
                    ForEach(results) { result in
                        Button {
                            jump(to: result)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("第 \(result.pageIndex + 1) 页")
                                    .font(.caption)
                                    .foregroundColor(.secondary)

                                Text(result.preview)
                                    .font(.body)
                                    .lineLimit(3)
                                    .foregroundColor(.primary)
                            }
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)

            TextField("搜索全文...", text: $query)
                .textFieldStyle(.plain)
                .onSubmit {
                    performSearch()
                }

            if !query.isEmpty {
                Button {
                    query = ""
                    results = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .background(Color(NSColor.textBackgroundColor))
        .cornerRadius(6)
        .padding(8)
    }

    private func performSearch() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 1 else {
            results = []
            return
        }

        isSearching = true
        results = []

        let doc = document
        Task.detached(priority: .userInitiated) {
            let selections = doc.findString(text, withOptions: .caseInsensitive)
            var localResults: [SearchResult] = []
            for selection in selections {
                guard let page = selection.pages.first else { continue }
                let pageIndex = doc.index(for: page)
                let preview = selection.string ?? ""
                localResults.append(SearchResult(
                    pageIndex: pageIndex,
                    selection: selection,
                    preview: preview
                ))
                if localResults.count >= 200 { break }
            }
            let finalResults = localResults

            await MainActor.run {
                self.results = finalResults
                self.isSearching = false
            }
        }
    }

    private func jump(to result: SearchResult) {
        guard let pdfView = pdfView else { return }
        pdfView.setCurrentSelection(result.selection, animate: true)
        pdfView.go(to: result.selection)
    }
}

struct SearchResult: Identifiable {
    let id = UUID()
    let pageIndex: Int
    let selection: PDFSelection
    let preview: String
}

struct SearchEmptyState: View {
    let text: String
    var body: some View {
        VStack {
            Spacer()
            Text(text)
                .foregroundColor(.secondary)
            Spacer()
        }
    }
}
