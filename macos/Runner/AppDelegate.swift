import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    // Tighten shared URLCache to avoid retaining large HTTP response buffers in memory.
    URLCache.shared = URLCache(
      memoryCapacity: 4 * 1024 * 1024,
      diskCapacity: 16 * 1024 * 1024,
      diskPath: nil
    )
    super.applicationDidFinishLaunching(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
