import AppKit
import OpenStatKit
import CPUModule
import MemoryModule
import NetworkModule
import GPUModule
import SensorsModule
import DiskModule
import SoundModule

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = MenuBarController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // AIDEV-NOTE: module registration order = left-to-right order of the menu-bar items.
        controller.register(CPUModule())
        controller.register(GPUModule())
        controller.register(SensorsModule())
        controller.register(MemoryModule())
        controller.register(NetworkModule())
        controller.register(DiskModule())
        controller.register(SoundModule())
        controller.updates = Updater.shared.start()
        controller.start()
        Log.general.info("OpenStat launched [OS-BOOT01]")
        PrivilegedHelper.shared.refresh()
        // AIDEV-NOTE: OS-WELCOME-ASK; the app is drag-installed, so first launch is the install
        // moment: greet once and offer the optional extras there. `--welcome` shows it again.
        let preferences = Preferences.shared
        if !preferences.welcomeShown || CommandLine.arguments.contains("--welcome") {
            preferences.welcomeShown = true
            controller.showWelcome()
        }
    }

    /// Opening the app again while it runs shows Settings: the way back in when macOS has hidden the
    /// items for lack of room in the menu bar (there is no Dock icon to click).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { controller.showSettings() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }
}
