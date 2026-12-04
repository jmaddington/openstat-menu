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
        offerHelperOnce()
    }

    /// First launch only: ask whether to install the optional administrator helper. The answer can
    /// be changed any time in Settings.
    ///
    /// AIDEV-NOTE: OS-HELPER-ASK; the app is drag-installed, so first launch is the install moment.
    private func offerHelperOnce() {
        let preferences = Preferences.shared
        let helper = PrivilegedHelper.shared
        guard helper.state == .off, !preferences.helperPrompted else { return }
        preferences.helperPrompted = true
        let alert = NSAlert()
        alert.messageText = "Show system processes too?"
        alert.informativeText = "OpenStat can list only your own processes unless you install its helper, which runs as administrator and reports every process's CPU and memory use. It reads usage figures only. You can change this any time in Settings."
        alert.addButton(withTitle: "Not Now")
        alert.addButton(withTitle: "Install Helper")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            helper.setEnabled(true)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }
}
