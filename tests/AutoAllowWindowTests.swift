import AppKit

@main
struct AutoAllowWindowTests {
    static func main() {
        _ = NSApplication.shared
        let suite = "AIPromptBridge-AutoAllowWindowTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let policy = AutoAllowPolicy(defaults: defaults)
        let dialog: [String: Any] = ["id": "ticket", "auto_allow_key": "key", "pid": 42,
                                   "app_name": "Virtual Rideout", "app": "example.fixture", "title": "Test alert",
                                   "text": ["Harmless text"], "buttons": [["label": "Allow", "enabled": true, "press_supported": true]], "fields": [[String: Any]]()]
        let controller = AutoAllowController(policy: policy, scan: { ["status": "ok", "dialogs": [dialog], "running_pids": [42], "coverage": [["pid": 42, "status": "inspected"]]] },
                                            press: { _, reply in reply(["status": "delivered"]) }, canRun: { true }, canObserve: { true })
        controller.tick()
        let ui = AutoAllowWindowController(controller: controller, changed: {})
        let window = ui.window!
        check(ui.externalDrives.state == .on, "Global external-drive option is checked by default")
        ui.externalDrives.performClick(nil)
        check(!policy.externalDrivesEnabled && !policy.enabled, "Global switch can opt out without editing name rules")
        ui.externalDrives.performClick(nil)
        check(policy.externalDrivesEnabled, "Global switch enables without any selected app names")
        window.contentView!.layoutSubtreeIfNeeded()
        func check(_ value: Bool, _ message: String) { if !value { fatalError(message) } }
        check(ui.table.numberOfRows == 1, "Native history table shows detected alert")
        ui.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        check(ui.details.string.contains("Harmless text"), "Selecting history shows alert details")
        check(ui.addFromHistory.isEnabled, "History permits selecting the requesting app")
        ui.addFromHistory.performClick(nil)
        check(policy.enabled && policy.appNames == ["Virtual Rideout"], "History selection enables rule by displayed name")
        check(ui.names.string == "Virtual Rideout" && ui.enabled.state == .on, "App list and switch reflect selection")
        ui.names.string = "Virtual Rideout\nOther App"
        ui.enabled.performClick(nil)
        check(!policy.enabled && policy.appNames == ["Virtual Rideout", "Other App"], "Native switch saves edited app list and disables mode")
        policy.configure(enabled: true, appNames: ["CLI Selected App"])
        ui.refresh()
        check(ui.names.string == "CLI Selected App" && ui.enabled.state == .on, "CLI updates appear in GUI")
        policy.setExternalDrivesEnabled(false)
        ui.refresh()
        check(ui.externalDrives.state == .off && ui.enabled.state == .on, "CLI global setting updates the GUI independently")
        func checkFrames(_ view: NSView) {
            for child in view.subviews {
                let frame = child.convert(child.bounds, to: window.contentView!)
                check(frame.minY >= -1 && frame.maxY <= window.contentView!.bounds.height + 1, "Native controls fit vertically: \(type(of: child)) \(frame)")
                if !(child is NSScrollView) { checkFrames(child) }
            }
        }
        checkFrames(window.contentView!)
        print("PASS: native history table, alert details, selecting app names, mode switch, external CLI updates, and window layout")
    }
}
