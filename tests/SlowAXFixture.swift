import AppKit

/// App-level windows remain accessible, but reading a child stalls this fixture.
/// This reproduces the timeout-inheritance bug without starving the real Mac.
final class SlowWindow: NSWindow {
    override func accessibilityChildren() -> [Any]? {
        Thread.sleep(forTimeInterval: 5)
        return super.accessibilityChildren()
    }
}

final class SlowFixture: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        window = SlowWindow(contentRect: NSRect(x: 0, y: 0, width: 260, height: 80),
                            styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "AIPromptBridge stalled AX fixture"
        window.orderBack(nil)
    }
}
let app = NSApplication.shared
let delegate = SlowFixture()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
