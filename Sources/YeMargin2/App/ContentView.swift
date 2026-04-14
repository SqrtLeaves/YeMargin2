import SwiftUI

struct ContentView: View {
    @State private var navigationPath = NavigationPath()

    var body: some View {
        NavigationStack(path: $navigationPath) {
            VaultListView(navigationPath: $navigationPath)
                .navigationDestination(for: PDFDocumentRecord.self) { record in
                    ReaderContainerView(record: record)
                }
        }
    }
}
