import AppKit

final class AutoAllowFixture: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 180), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Auto-allow fixture"
        window.center(); window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "AIPromptBridge auto-allow test"
        alert.informativeText = "Harmless fixture. This changes no permissions or settings."
        let negative = CommandLine.arguments.contains("--negative")
        alert.addButton(withTitle: negative ? "Delete" : "Allow")
        alert.addButton(withTitle: "Cancel")
        if CommandLine.arguments.contains("--password") {
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
            field.placeholderString = "Dummy value, leave empty"
            alert.accessoryView = field
        }
        alert.beginSheetModal(for: window) { response in
            let result = response == .alertFirstButtonReturn ? (negative ? "deleted" : "allowed") : "cancelled"
            if let index = CommandLine.arguments.firstIndex(of: "--result"), index + 1 < CommandLine.arguments.count {
                try? result.write(toFile: CommandLine.arguments[index + 1], atomically: true, encoding: .utf8)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
        }
    }
}
let app = NSApplication.shared
let delegate = AutoAllowFixture()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
