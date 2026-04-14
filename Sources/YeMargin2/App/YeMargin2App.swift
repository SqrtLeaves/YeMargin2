import SwiftUI
import SwiftData
import AppKit

@main
struct YeMargin2App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1200, height: 800)
        .modelContainer(for: [Vault.self, Folder.self, Category.self, PDFDocumentRecord.self, DocumentAnnotation.self])
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }
}
