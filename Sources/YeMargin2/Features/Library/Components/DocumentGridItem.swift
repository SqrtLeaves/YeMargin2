import SwiftUI
import PDFKit
import AppKit

struct DocumentGridItem: View {
    let record: PDFDocumentRecord
    @State private var thumbnail: NSImage?

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.08))
                    .aspectRatio(3/4, contentMode: .fit)

                if let thumb = thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .scaledToFit()
                        .cornerRadius(6)
                        .padding(4)
                } else {
                    Image(systemName: "doc.text.fill")
                        .font(.system(size: 36))
                        .foregroundColor(.accentColor)
                }
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 2) {
                Text(record.title)
                    .font(.caption)
                    .fontWeight(.medium)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                Text("\(record.pageCount) 页")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .frame(height: 180)
        .task(priority: .background) {
            guard let url = record.fileURL else { return }
            let image = ThumbnailCache.shared.thumbnail(for: url, size: NSSize(width: 200, height: 280))
            await MainActor.run {
                self.thumbnail = image
            }
        }
    }
}
