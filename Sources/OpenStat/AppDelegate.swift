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
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }
}
