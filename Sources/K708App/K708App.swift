import SwiftUI

@main
struct K708App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("K708", id: "main") {
            ContentView(model: .shared)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    AppModel.shared.refresh()
                }
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !AppModel.shared.isUploading
    }

    /// Salir a media subida dejaría la pantalla a medias.
    @MainActor func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppModel.shared.isUploading else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Hay una subida en curso"
        alert.informativeText = "Espera a que termine para no dejar la pantalla del teclado a medias."
        alert.runModal()
        return .terminateCancel
    }
}
