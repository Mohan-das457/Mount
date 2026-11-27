import AppKit
import ILandCore

@MainActor
final class ILandAppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: ILandCoordinator?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let coordinator = ILandCoordinator()
        coordinator.start()
        self.coordinator = coordinator
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.stop()
    }
}

@main
struct ILandMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = ILandAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
