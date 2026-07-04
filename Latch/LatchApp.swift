import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidResignActive(_ notification: Notification) {
        NotificationCenter.default.post(name: .focusNoteAppDidResignActive, object: nil)
    }
}

extension Notification.Name {
    static let focusNoteAppDidResignActive = Notification.Name("focusNoteAppDidResignActive")
}

@main
struct LatchWritingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MainScene()
    }
}
