import Foundation

/// App rules use displayed names; external-drive consent has its own global rule.
final class AutoAllowPolicy {
    private let defaults: UserDefaults
    private let key = "autoAllow"
    static let systemHelpers: Set<String> = [
        "com.apple.UserNotificationCenter", "com.apple.notificationcenterui",
        "com.apple.SecurityAgent", "com.apple.CoreServicesUIAgent", "com.apple.tccd"
    ]
    // Ordered to prefer a lasting permission when the dialog offers several choices.
    static let approvalLabels = [
        "Always Allow", "Allow", "Allow Once", "Allow While Using App",
        "Allow While Using the App", "Allow for One Month", "Allow for a Month",
        "Allow for 1 Month", "Allow for One Day", "Allow Anyway", "Allow & Restart",
        "Grant Access", "Authorize", "Enable", "Accept", "Agree", "Open",
        "Continue", "Yes", "OK"
    ]

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var enabled: Bool { defaults.dictionary(forKey: key)?["enabled"] as? Bool ?? false }
    var appNames: [String] { defaults.dictionary(forKey: key)?["app_names"] as? [String] ?? [] }
    var externalDrivesEnabled: Bool { defaults.dictionary(forKey: key)?["external_drives"] as? Bool ?? true }
    var hasActiveRules: Bool { externalDrivesEnabled || (enabled && !appNames.isEmpty) }

    func configure(enabled: Bool, appNames: [String]) {
        var seen = Set<String>()
        let names = appNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert(Self.normalized($0)).inserted }
        var settings = defaults.dictionary(forKey: key) ?? [:]
        settings["enabled"] = enabled && !names.isEmpty
        settings["app_names"] = names
        defaults.set(settings, forKey: key)
    }

    func setExternalDrivesEnabled(_ enabled: Bool) {
        var settings = defaults.dictionary(forKey: key) ?? [:]
        settings["external_drives"] = enabled
        defaults.set(settings, forKey: key)
    }

    func disableAll() {
        configure(enabled: false, appNames: appNames)
        setExternalDrivesEnabled(false)
    }

    static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func matchesOwner(_ name: String) -> Bool {
        appNames.contains { Self.normalized($0) == Self.normalized(name) }
    }

    func matchingApp(in dialog: [String: Any]) -> String? {
        guard let owner = Self.requestingApp(in: dialog) else { return nil }
        return appNames.first { Self.normalized($0) == Self.normalized(owner) }
    }

    static func requestingApp(in dialog: [String: Any]) -> String? {
        let bundle = dialog["app"] as? String ?? ""
        if !Self.systemHelpers.contains(bundle) {
            let owner = dialog["app_name"] as? String ?? ""
            return owner.isEmpty ? nil : owner
        }
        // Only OS helper dialogs may identify a client through their visible text.
        // Require an explicit requester phrase, not a name mentioned in a message.
        let lines = [dialog["title"] as? String ?? ""] + (dialog["text"] as? [String] ?? [])
        let patterns = [
            "^\\s*[\"“‘']([^\"”’']+)[\"”’']\\s+(?:would like to|wants to|is requesting|needs to|requires|is an app downloaded)\\b",
            "^\\s*(?:allow|do you want to allow|do you want to open)\\s+[\"“‘']([^\"”’']+)[\"”’'](?:\\s|[?.]|$)",
            "^\\s*([^\"“”‘’']+?)\\s+(?:would like to|wants to|is requesting|needs to)\\b"
        ]
        var names: [String] = []
        for line in lines {
            for pattern in patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                      let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                      let range = Range(match.range(at: 1), in: line) else { continue }
                let name = String(line[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty, !names.contains(where: { normalized($0) == normalized(name) }) { names.append(name) }
                break
            }
        }
        return names.count == 1 ? names.first : nil
    }

    func approvalButton(in dialog: [String: Any]) -> String? {
        // Never submit a dialog that is waiting for a password or other text input.
        guard (dialog["fields"] as? [[String: Any]] ?? []).isEmpty else { return nil }
        let buttons = dialog["buttons"] as? [[String: Any]] ?? []
        for label in Self.approvalLabels {
            let matches = buttons.filter { Self.normalized($0["label"] as? String ?? "") == Self.normalized(label) }
            if matches.isEmpty { continue }
            guard matches.count == 1, let button = matches.first,
                  button["enabled"] as? Bool == true, button["press_supported"] as? Bool == true,
                  button["cancel"] as? Bool != true else { return nil }
            return button["label"] as? String
        }
        return nil
    }

    /// This global rule recognizes only the OS's external-drive file-access request.
    /// It never treats an arbitrary Allow button or a mention of a drive as consent.
    func externalDriveRequester(in dialog: [String: Any]) -> String? {
        guard Self.systemHelpers.contains(dialog["app"] as? String ?? ""),
              (dialog["fields"] as? [[String: Any]] ?? []).isEmpty else { return nil }
        let buttons = dialog["buttons"] as? [[String: Any]] ?? []
        let allow = buttons.filter { Self.normalized($0["label"] as? String ?? "") == "allow" }
        let deny = buttons.filter {
            Self.normalized($0["label"] as? String ?? "").replacingOccurrences(of: "’", with: "'") == "don't allow"
        }
        guard allow.count == 1, deny.count == 1, let button = allow.first,
              button["enabled"] as? Bool == true, button["press_supported"] as? Bool == true,
              button["cancel"] as? Bool != true else { return nil }
        let texts = dialog["text"] as? [String] ?? []
        let lines = [dialog["title"] as? String ?? ""] + texts + [texts.joined(separator: " ")]
        let pattern = "^(.+?)\\s+(?:would like to|wants to)\\s+access files on\\s+(?:a|an|the)\\s+(?:removable volume|external drive|external volume)\\.?$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        var names: [String] = []
        for line in lines {
            let text = line.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
            guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { continue }
            var name = String(text[range])
            for (start, end) in [("\"", "\""), ("“", "”"), ("‘", "’"), ("'", "'")] {
                if name.hasPrefix(start), name.hasSuffix(end), name.count > 2 {
                    name.removeFirst(); name.removeLast(); break
                }
            }
            guard !name.isEmpty else { continue }
            if !names.contains(where: { Self.normalized($0) == Self.normalized(name) }) { names.append(name) }
        }
        return names.count == 1 ? names.first : nil
    }

    func decision(in dialog: [String: Any]) -> (app: String, button: String, rule: String)? {
        if externalDrivesEnabled, let app = externalDriveRequester(in: dialog),
           let button = (dialog["buttons"] as? [[String: Any]])?.first(where: { Self.normalized($0["label"] as? String ?? "") == "allow" })?["label"] as? String {
            return (app, button, "external_drive_access")
        }
        if enabled, let app = matchingApp(in: dialog), let button = approvalButton(in: dialog) {
            return (app, button, "app_name")
        }
        return nil
    }

    var status: [String: Any] {
        ["enabled": hasActiveRules, "app_rules_enabled": enabled,
         "external_drives_enabled": externalDrivesEnabled, "app_names": appNames, "matching": "displayed_app_name",
         "approval_buttons": Self.approvalLabels]
    }
}

/// A bounded poller. Injection keeps scheduling and replay behavior testable without AX.
final class AutoAllowController {
    let policy: AutoAllowPolicy
    private let scan: (@escaping ([String: Any]) -> Void) -> Void
    private let press: ([String: Any], @escaping ([String: Any]) -> Void) -> Void
    private let canRun: () -> Bool
    private let canObserve: () -> Bool
    private var attempted: [String: Int] = [:]
    private var events: [String: (id: String, pid: Int)] = [:]
    private var busy = false
    private var scanning = false
    private var scanStarted: Date?
    private var lastScanFinished: Date?
    private var lastScanDuration: Double?
    private(set) var history: [[String: Any]] = []

    init(policy: AutoAllowPolicy, scan: @escaping () -> [String: Any],
         press: @escaping ([String: Any], @escaping ([String: Any]) -> Void) -> Void,
         canRun: @escaping () -> Bool, canObserve: @escaping () -> Bool) {
        self.policy = policy; self.scan = { reply in reply(scan()) }; self.press = press; self.canRun = canRun; self.canObserve = canObserve
    }

    init(policy: AutoAllowPolicy, scanAsync: @escaping (@escaping ([String: Any]) -> Void) -> Void,
         press: @escaping ([String: Any], @escaping ([String: Any]) -> Void) -> Void,
         canRun: @escaping () -> Bool, canObserve: @escaping () -> Bool) {
        self.policy = policy; self.scan = scanAsync; self.press = press; self.canRun = canRun; self.canObserve = canObserve
    }

    func tick() {
        guard !busy, canObserve() else { return }
        busy = true; scanning = true; scanStarted = Date()
        scan { [weak self] snapshot in
            guard let self else { return }
            self.scanning = false
            self.lastScanFinished = Date()
            self.lastScanDuration = self.scanStarted.map { Date().timeIntervalSince($0) }
            self.busy = false
            // Consent and rules may have changed while a slow app was scanned.
            guard self.canObserve() else { return }
            self.consume(snapshot)
        }
    }

    private func consume(_ snapshot: [String: Any]) {
        guard snapshot["status"] as? String == "ok" else { return }
        let dialogs = snapshot["dialogs"] as? [[String: Any]] ?? []
        let visible = Set(dialogs.compactMap { $0["auto_allow_key"] as? String })
        let inspected = Set((snapshot["coverage"] as? [[String: Any]] ?? []).filter {
            $0["status"] as? String == "inspected"
        }.compactMap { ($0["pid"] as? NSNumber)?.intValue })
        let running = Set((snapshot["running_pids"] as? [NSNumber] ?? []).map { $0.intValue })
        // Keep uncertain deliveries suppressed until a complete scan observes closure.
        attempted = attempted.filter { running.contains($0.value) && (visible.contains($0.key) || !inspected.contains($0.value)) }
        events = events.filter { running.contains($0.value.pid) && (visible.contains($0.key) || !inspected.contains($0.value.pid)) }
        for dialog in dialogs {
            guard let key = dialog["auto_allow_key"] as? String,
                  let pid = (dialog["pid"] as? NSNumber)?.intValue, events[key] == nil else { continue }
            let eventID = UUID().uuidString
            events[key] = (eventID, pid)
            history.insert(["id": eventID, "time": Date().timeIntervalSince1970,
                            "app_name": policy.externalDriveRequester(in: dialog) ?? Self.displayApp(dialog), "owner_name": dialog["app_name"] as? String ?? "",
                            "can_select_app": policy.externalDriveRequester(in: dialog) != nil || AutoAllowPolicy.requestingApp(in: dialog) != nil,
                            "title": dialog["title"] as? String ?? "", "text": dialog["text"] as? [String] ?? [],
                            "buttons": (dialog["buttons"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String },
                            "status": "manual", "message": "Waiting for manual action or a matching auto-allow rule."], at: 0)
            history = Array(history.prefix(100))
        }
        // Never repeat a delivered action just because its dialog is still present.
        guard policy.hasActiveRules, canRun(), attempted.count < 1000 else { return }
        for dialog in dialogs {
            guard let decision = policy.decision(in: dialog),
                  let id = dialog["id"] as? String, let key = dialog["auto_allow_key"] as? String,
                  let pid = (dialog["pid"] as? NSNumber)?.intValue, attempted[key] == nil else { continue }
            guard policy.hasActiveRules, canRun() else { return }
            attempted[key] = pid
            busy = true
            let eventID = events[key]?.id
            update(eventID, values: ["status": "approving", "button": decision.button, "app_name": decision.app, "rule": decision.rule])
            press(["op": "press", "id": id, "button": decision.button, "deadline": Date().timeIntervalSince1970 + 3]) { [weak self] result in
                guard let self else { return }
                self.busy = false
                self.update(eventID, values: ["status": result["status"] as? String ?? "unknown",
                                             "observed": result["observed"] as? String ?? "",
                                             "message": result["message"] as? String ?? ""])
            }
            return // One freshly revalidated action per poll.
        }
    }

    private static func displayApp(_ dialog: [String: Any]) -> String {
        AutoAllowPolicy.requestingApp(in: dialog) ?? (dialog["app_name"] as? String ?? "Unknown app")
    }

    private func update(_ id: String?, values: [String: Any]) {
        guard let id, let index = history.firstIndex(where: { $0["id"] as? String == id }) else { return }
        history[index].merge(values) { _, new in new }
    }

    var status: [String: Any] {
        var result = policy.status
        result["active"] = policy.hasActiveRules && canRun()
        result["external_drives_active"] = policy.externalDrivesEnabled && canRun()
        result["recent_actions"] = history
        result["scanning"] = scanning
        result["scan_wait_seconds"] = scanning ? scanStarted.map { Date().timeIntervalSince($0) } ?? 0 : 0
        if let lastScanFinished { result["last_scan_finished_at"] = lastScanFinished.timeIntervalSince1970 }
        if let lastScanDuration { result["last_scan_duration_seconds"] = lastScanDuration }
        return result
    }
}
