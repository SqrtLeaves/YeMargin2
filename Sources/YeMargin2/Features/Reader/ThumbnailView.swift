import SwiftUI
import PDFKit

struct ThumbnailView: View {
    let document: PDFDocument
    let pdfView: PDFView?

    @State private var thumbnails: [PageThumbnail] = []
    @State private var selectedPageIndex: Int? = nil

    var body: some View {
        List(selection: $selectedPageIndex) {
            ForEach(thumbnails) { item in
                Button {
                    jump(to: item.page)
                    selectedPageIndex = item.index
                } label: {
                    HStack(spacing: 12) {
                        Image(nsImage: item.image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 60, height: 80)
                            .cornerRadius(4)
                            .shadow(radius: 1)

                        Text("第 \(item.index + 1) 页")
                            .font(.subheadline)
                            .foregroundColor(.primary)

                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(selectedPageIndex == item.index ? Color.accentColor.opacity(0.1) : Color.clear)
            }
        }
        .listStyle(.plain)
        .onAppear(perform: generateThumbnails)
        .onChange(of: document) {
            generateThumbnails()
        }
    }

    private func generateThumbnails() {
        thumbnails = []
        let pageCount = document.pageCount
        Task.detached(priority: .userInitiated) {
            let size = NSSize(width: 120, height: 160)
            var localItems: [PageThumbnail] = []
            for index in 0..<pageCount {
                guard let page = self.document.page(at: index) else { continue }
                let image = page.thumbnail(of: size, for: .cropBox)
                localItems.append(PageThumbnail(index: index, page: page, image: image))
            }
            let finalItems = localItems
            await MainActor.run {
                self.thumbnails = finalItems
            }
        }
    }

    private func jump(to page: PDFPage) {
        guard let pdfView = pdfView else { return }
        pdfView.go(to: page)
    }
}

struct PageThumbnail: Identifiable {
    let id = UUID()
    let index: Int
    let page: PDFPage
    let image: NSImage
}
