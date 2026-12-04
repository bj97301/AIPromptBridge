import Foundation

@main
struct AutoAllowTests {
    static func main() {
        let suite = "AIPromptBridge-AutoAllowTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let policy = AutoAllowPolicy(defaults: defaults)
        func check(_ value: Bool, _ message: String) { if !value { fatalError(message) } }
        func button(_ label: String, enabled: Bool = true, cancel: Bool = false) -> [String: Any] {
            ["label": label, "enabled": enabled, "press_supported": true, "cancel": cancel]
        }
        var dialog: [String: Any] = [
            "id": "fresh-ticket", "auto_allow_key": "instance-one", "pid": 42,
            "app_name": "Virtual Rideout", "app": "example.original", "title": "Permission",
            "text": ["Allow access?"], "fields": [[String: Any]](),
            "buttons": [button("Allow"), button("Don't Allow", cancel: true)]
        ]
        check(!policy.enabled && policy.appNames.isEmpty, "Automatic approval requires configuration")
        check(policy.externalDrivesEnabled && policy.hasActiveRules, "Global external-drive approvals default on without selected app names")
        var drive: [String: Any] = ["id": "drive-ticket", "auto_allow_key": "drive", "pid": 84,
                                   "app": "com.apple.UserNotificationCenter", "app_name": "UserNotificationCenter",
                                   "title": "", "text": ["“python3.14” would like to access files on a removable volume."],
                                   "fields": [[String: Any]](), "buttons": [button("Don't Allow", cancel: true), button("Allow")]]
        check(policy.decision(in: drive)?.app == "python3.14" && policy.decision(in: drive)?.rule == "external_drive_access", "Screenshot prompt matches globally")
        for name in ["Python", "node", "An Unlisted App", "Bob's Script"] {
            drive["text"] = ["“\(name)” would like to access files on a removable volume."]
            check(policy.decision(in: drive)?.app == name, "All requesting apps match without name rules")
        }
        drive["text"] = ["“node” would like to", "access files on a removable volume."]
        check(policy.decision(in: drive)?.app == "node", "Split and wrapped Accessibility text matches")
        for text in ["“Python” would like to access the microphone.", "“Python” would like to access files in your Documents folder.", "“Python” would like to access files on a network volume.", "Help says Python would like to access files on a removable volume. More text."] {
            drive["text"] = [text]
            check(policy.decision(in: drive) == nil, "Other permission types and incidental mentions remain manual")
        }
        drive["text"] = ["“python3.14” would like to access files on a removable volume."]
        drive["app"] = "example.regular"
        check(policy.decision(in: drive) == nil, "A regular app's similar-looking dialog does not trigger global permission rule")
        drive["app"] = "com.apple.UserNotificationCenter"
        drive["fields"] = [["secure": true]]
        check(policy.decision(in: drive) == nil, "Global rule excludes authentication forms")
        drive["fields"] = [[String: Any]]()
        drive["buttons"] = [button("Allow"), button("Allow"), button("Don't Allow")]
        check(policy.decision(in: drive) == nil, "Global rule rejects ambiguous Allow controls")
        drive["buttons"] = [button("Allow", enabled: false), button("Don't Allow")]
        check(policy.decision(in: drive) == nil, "Global rule rejects disabled Allow controls")
        drive["buttons"] = [button("Allow"), button("Don't Allow")]
        policy.setExternalDrivesEnabled(false)
        check(policy.decision(in: drive) == nil && !AutoAllowPolicy(defaults: defaults).externalDrivesEnabled, "Global opt-out persists")
        policy.configure(enabled: false, appNames: ["Virtual Rideout"])
        check(!policy.externalDrivesEnabled, "Saving app-name settings preserves global opt-out")
        policy.setExternalDrivesEnabled(true)
        policy.configure(enabled: true, appNames: [" Virtual Rideout ", "virtual rideout", ""])
        check(policy.appNames == ["Virtual Rideout"] && AutoAllowPolicy(defaults: defaults).enabled, "Names deduplicate and persist")
        check(policy.matchingApp(in: dialog) == "Virtual Rideout", "Owner name matches")
        dialog["app"] = "example.rebuilt"; dialog["pid"] = 84
        check(policy.matchingApp(in: dialog) != nil, "Replacement binary, bundle ID and process ID do not change name rule")
        dialog["app_name"] = "Virtual Rideout Helper"
        check(policy.matchingApp(in: dialog) == nil, "App names are exact, not substring matches")
        dialog["app_name"] = "virtual rideout"
        check(policy.matchingApp(in: dialog) != nil, "Name matching ignores capitalization")
        for text in ["“Virtual Rideout” would like to access the microphone.", "Virtual Rideout wants to record your screen.", "Allow \"Virtual Rideout\" to use Bluetooth?", "“Virtual Rideout” is requesting to bypass the system private window picker.", "“Virtual Rideout” is an app downloaded from the Internet. Are you sure you want to open it?"] {
            dialog["app"] = "com.apple.UserNotificationCenter"; dialog["app_name"] = "UserNotificationCenter"; dialog["text"] = [text]
            check(policy.matchingApp(in: dialog) == "Virtual Rideout", "OS requester phrase matches: " + text)
        }
        for text in ["Another app would like to access Virtual Rideout.", "A message mentioning Virtual Rideout", "“Virtual Rideout Helper” would like to access files."] {
            dialog["text"] = [text]
            check(policy.matchingApp(in: dialog) == nil, "Incidental name and helper suffix do not match")
        }
        dialog["text"] = ["“Virtual Rideout” would like to access files.", "“Other App” would like to access files."]
        check(policy.matchingApp(in: dialog) == nil, "Conflicting requester identities remain manual")
        dialog["app"] = "example.untrusted"; dialog["text"] = ["“Virtual Rideout” would like to access files."]
        check(policy.matchingApp(in: dialog) == nil, "Another app cannot match by putting a trusted name in its text")
        check(policy.approvalButton(in: dialog) == "Allow", "Allow wins over Don't Allow")
        dialog["buttons"] = [button("Delete", cancel: false), button("Cancel")]
        check(policy.approvalButton(in: dialog) == nil, "Unknown and destructive default buttons remain manual")
        dialog["buttons"] = [button("Allow"), button("Allow")]
        check(policy.approvalButton(in: dialog) == nil, "Duplicate approval labels are ambiguous")
        dialog["buttons"] = [button("Allow", enabled: false), button("OK")]
        check(policy.approvalButton(in: dialog) == nil, "Disabled primary approval is not bypassed")
        dialog["buttons"] = [button("Allow", cancel: true)]
        check(policy.approvalButton(in: dialog) == nil, "Cancel-role controls are never selected")
        dialog["buttons"] = [button("OK")]; dialog["fields"] = [["secure": true]]
        check(policy.approvalButton(in: dialog) == nil, "Passwords are never auto-submitted")
        dialog["fields"] = [["secure": false]]
        check(policy.approvalButton(in: dialog) == nil, "Text-entry forms remain manual")
        dialog["fields"] = [[String: Any]](); dialog["app_name"] = "Virtual Rideout"; dialog["pid"] = 42
        dialog["buttons"] = [button("Allow Once"), button("Always Allow")]
        check(policy.approvalButton(in: dialog) == "Always Allow", "Prefer persistent permission when offered")

        var observe = true; var run = true; var scans = 0; var presses = 0
        var snapshot: [String: Any] = ["status": "ok", "dialogs": [dialog], "running_pids": [42], "coverage": [["pid": 42, "status": "inspected"]]]
        var finish: (([String: Any]) -> Void)?
        let controller = AutoAllowController(policy: policy, scan: { scans += 1; return snapshot }, press: { request, reply in
            presses += 1; check(request["id"] as? String == "fresh-ticket", "Press uses latest ticket")
            finish = reply
        }, canRun: { run }, canObserve: { observe })
        policy.configure(enabled: false, appNames: policy.appNames)
        controller.tick()
        check(scans == 1 && presses == 0 && controller.history.count == 1, "History records alerts while auto-allow is disabled")
        controller.tick()
        check(controller.history.count == 1, "Polling does not duplicate the same alert")
        policy.configure(enabled: true, appNames: policy.appNames); run = false
        controller.tick(); check(presses == 0, "Revoked button access or consent prevents delivery")
        run = true; controller.tick(); check(presses == 1, "Enabling matching names approves a visible alert")
        let scansBefore = scans; controller.tick(); check(scans == scansBefore, "An in-flight action prevents concurrent polls")
        finish?(["status": "delivered", "observed": "dialog_still_present"])
        controller.tick(); check(presses == 1, "Unchanged delivered dialog is not pressed again")
        check(controller.history[0]["status"] as? String == "delivered", "Alert history shows automatic delivery")
        snapshot["dialogs"] = [[String: Any]](); snapshot["coverage"] = [["pid": 42, "status": "partial"]]
        controller.tick()
        snapshot["dialogs"] = [dialog]; controller.tick(); check(presses == 1, "Partial scans do not reset delivery suppression")
        snapshot["dialogs"] = [[String: Any]](); snapshot["coverage"] = [["pid": 42, "status": "inspected"]]
        controller.tick()
        snapshot["dialogs"] = [dialog]; controller.tick(); check(presses == 2, "A new occurrence can be approved after observed closure")
        finish?(["status": "stale"])
        controller.tick(); check(presses == 2, "Failed or uncertain delivery is not blindly retried")
        observe = false; let stoppedAt = scans; controller.tick(); check(scans == stoppedAt, "Pausing stops observation as well")
        policy.configure(enabled: true, appNames: [])
        check(!policy.enabled, "An empty list never enables global approval")
        let operationPolicy = OperationPolicy(defaults: defaults)
        operationPolicy.set(.buttons, false)
        check(operationPolicy.denial(for: ["op": "auto-allow.enable"])?["status"] as? String == "operation_not_allowed", "Native CLI enable obeys button policy")
        check(operationPolicy.denial(for: ["op": "auto-allow.disable"]) == nil, "Stopping always remains available")
        check(operationPolicy.denial(for: ["op": "auto-allow.external-drives", "enabled": true]) != nil, "Native global enable obeys button policy")
        check(operationPolicy.denial(for: ["op": "auto-allow.external-drives", "enabled": false]) == nil, "Global opt-out does not require button permission")
        observe = true; run = true
        snapshot["dialogs"] = [drive]; snapshot["running_pids"] = [84]; snapshot["coverage"] = [["pid": 84, "status": "inspected"]]
        let globalController = AutoAllowController(policy: policy, scan: { snapshot }, press: { request, reply in
            check(request["button"] as? String == "Allow", "Global policy presses exact Allow")
            reply(["status": "delivered", "observed": "dialog_no_longer_found"])
        }, canRun: { run }, canObserve: { observe })
        globalController.tick()
        check(globalController.history.first?["rule"] as? String == "external_drive_access", "Global approvals record the matched rule in history")
        policy.disableAll()
        check(!policy.enabled && !policy.externalDrivesEnabled && !policy.hasActiveRules, "Pause and disable stop both automatic modes")
        var delayedScan: (([String: Any]) -> Void)?
        var asyncScans = 0; var asyncPresses = 0
        policy.configure(enabled: true, appNames: ["Virtual Rideout"])
        let asynchronous = AutoAllowController(policy: policy, scanAsync: { reply in
            asyncScans += 1; delayedScan = reply
        }, press: { _, reply in asyncPresses += 1; reply(["status": "delivered"]) },
           canRun: { run }, canObserve: { observe })
        asynchronous.tick(); asynchronous.tick()
        check(asyncScans == 1 && asynchronous.status["scanning"] as? Bool == true,
              "A delayed AX scan is single flight and status remains available")
        observe = false
        delayedScan?(["status": "ok", "dialogs": [dialog], "running_pids": [42], "coverage": []])
        check(asyncPresses == 0 && asynchronous.history.isEmpty, "Pausing while AX is blocked discards its late result")
        observe = true; asynchronous.tick(); policy.disableAll()
        delayedScan?(["status": "ok", "dialogs": [dialog], "running_pids": [42], "coverage": []])
        check(asyncPresses == 0, "Disabling rules while scanning prevents late approval")
        print("PASS: name persistence, rebuilt apps, OS attribution, button selection, input exclusion, history, pause, concurrency, closure, replay suppression, and native gates")
    }
}
