import AppKit

/// Requests directory enumeration only. Never reads file contents or returns names.
final class ExternalDriveFixture: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        guard let volumeIndex = args.firstIndex(of: "--volume"), volumeIndex + 1 < args.count,
              let resultIndex = args.firstIndex(of: "--result"), resultIndex + 1 < args.count else {
            NSApp.terminate(nil); return
        }
        let volume = args[volumeIndex + 1], output = args[resultIndex + 1]
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "External drive access test"
        let label = NSTextField(wrappingLabelWithString: "Waiting for macOS external-drive permission. This test only lists the drive root and does not read or modify files.")
        label.frame = NSRect(x: 20, y: 25, width: 380, height: 65)
        window.contentView?.addSubview(label)
        window.center(); window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.global(qos: .userInitiated).async {
            let result: [String: Any]
            do {
                _ = try FileManager.default.contentsOfDirectory(atPath: volume)
                result = ["status": "ok", "directory_listed": true, "file_contents_read": false]
            } catch {
                let error = error as NSError
                result = ["status": "failed", "error_domain": error.domain, "error_code": error.code]
            }
            if let data = try? JSONSerialization.data(withJSONObject: result) {
                try? data.write(to: URL(fileURLWithPath: output), options: .atomic)
            }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
let app = NSApplication.shared
let delegate = ExternalDriveFixture()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
