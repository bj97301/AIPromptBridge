import AppKit

final class AutoAllowWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    let controller: AutoAllowController
    let changed: () -> Void
    let enabled = NSButton(checkboxWithTitle: "Auto-allow prompts for selected apps", target: nil, action: nil)
    let externalDrives = NSButton(checkboxWithTitle: "Auto-allow external drive access for all apps", target: nil, action: nil)
    let names = NSTextView()
    let runningApps = NSPopUpButton()
    let statusLabel = NSTextField(wrappingLabelWithString: "")
    let table = NSTableView()
    let details = NSTextView()
    let addFromHistory = NSButton(title: "Auto-allow selected app", target: nil, action: nil)
    private var rows: [[String: Any]] = []
    private var loadedNames: [String] = []
    private var loadedEnabled = false
    private var loadedExternalDrives: Bool?

    init(controller: AutoAllowController, changed: @escaping () -> Void) {
        self.controller = controller; self.changed = changed
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 760),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Auto-allow & alert history"
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        let stack = NSStackView()
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 24)
        ])
        func label(_ text: String, size: CGFloat) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: text)
            field.font = .systemFont(ofSize: size)
            field.widthAnchor.constraint(equalToConstant: 744).isActive = true
            return field
        }
        stack.addArrangedSubview(label("Automatic approvals", size: 24))
        stack.addArrangedSubview(label("External drive access is allowed globally by default. Other recognized approval buttons use your selected app names. Password and text-entry dialogs need manual input.", size: 13))
        externalDrives.target = self; externalDrives.action = #selector(toggleExternalDrives)
        externalDrives.withHelp("On by default. Press Allow on macOS removable-volume file-access requests from any app, including Python. The app-name list does not restrict this rule.")
        stack.addArrangedSubview(externalDrives)
        enabled.target = self; enabled.action = #selector(applyNames)
        enabled.withHelp("Enable automatic approval for the saved app names. Requires acknowledgment, Accessibility, and allowed prompt buttons.")
        stack.addArrangedSubview(enabled)
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.widthAnchor.constraint(equalToConstant: 744).isActive = true
        stack.addArrangedSubview(statusLabel)
        stack.addArrangedSubview(label("Selected apps, one displayed name per line. For example: Virtual Rideout", size: 13))
        names.isRichText = false; names.font = .systemFont(ofSize: 13)
        names.isAutomaticQuoteSubstitutionEnabled = false
        names.setAccessibilityLabel("App names to auto-allow")
        names.withHelp("Enter exact displayed app names, one per line, then choose Apply app names. Matching ignores capitalization, but does not use binary paths or signatures.")
        stack.addArrangedSubview(scroll(names, height: 82))
        let selection = NSStackView(); selection.spacing = 10
        runningApps.widthAnchor.constraint(equalToConstant: 270).isActive = true
        runningApps.withHelp("Choose a currently running app by its displayed name.")
        selection.addArrangedSubview(runningApps)
        selection.addArrangedSubview(NSButton(title: "Add app", target: self, action: #selector(addRunningApp))
            .withHelp("Add the selected running app's name to the list. Rebuilt versions with the same name match too."))
        selection.addArrangedSubview(NSButton(title: "Apply app names", target: self, action: #selector(applyNames))
            .withHelp("Save the edited app names and the auto-allow switch."))
        stack.addArrangedSubview(selection)
        stack.addArrangedSubview(label("Recent alerts", size: 18))
        for (id, title, width) in [("time", "Time", 85.0), ("app_name", "App", 155.0), ("prompt", "Alert", 330.0), ("result", "Action", 150.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title; column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self; table.delegate = self
        table.rowHeight = 25
        table.setAccessibilityLabel("Detected alert history")
        stack.addArrangedSubview(scroll(table, height: 145))
        details.isEditable = false; details.isRichText = false; details.font = .systemFont(ofSize: 12)
        details.setAccessibilityLabel("Selected alert details")
        stack.addArrangedSubview(scroll(details, height: 94))
        let actions = NSStackView(); actions.spacing = 10
        addFromHistory.target = self; addFromHistory.action = #selector(addSelectedAlertApp)
        addFromHistory.withHelp("Add the selected alert's requesting app name and enable auto-allow for the selected apps.")
        actions.addArrangedSubview(addFromHistory)
        actions.addArrangedSubview(NSButton(title: "Disable auto-allow", target: self, action: #selector(disable))
            .withHelp("Stop both global external-drive approvals and selected-app approvals. Keep the saved app list."))
        actions.addArrangedSubview(NSButton(title: "Done", target: self, action: #selector(done)))
        stack.addArrangedSubview(actions)
        stack.addArrangedSubview(label("History holds the latest 100 detected alerts in memory and clears when the app quits. System prompts match only when their text explicitly identifies the requesting app. New builds may still need macOS permissions.", size: 12))
        refresh(force: true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func scroll(_ view: NSView, height: CGFloat) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder
        scroll.widthAnchor.constraint(equalToConstant: 744).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: height).isActive = true
        if let text = view as? NSTextView {
            text.frame = NSRect(x: 0, y: 0, width: 724, height: height)
            text.textContainerInset = NSSize(width: 6, height: 6)
            text.isVerticallyResizable = true; text.isHorizontallyResizable = false
            text.autoresizingMask = .width
            text.textContainer?.widthTracksTextView = true
        }
        scroll.documentView = view
        return scroll
    }

    func refresh(force: Bool = false) {
        let policy = controller.policy
        if force || policy.appNames != loadedNames || policy.enabled != loadedEnabled {
            loadedNames = policy.appNames; loadedEnabled = policy.enabled
            names.string = loadedNames.joined(separator: "\n")
            enabled.state = loadedEnabled ? .on : .off
        }
        if force || loadedExternalDrives != policy.externalDrivesEnabled {
            loadedExternalDrives = policy.externalDrivesEnabled
            externalDrives.state = policy.externalDrivesEnabled ? .on : .off
        }
        let activeRules = [policy.externalDrivesEnabled ? "external drive access for all apps" : nil,
                           policy.enabled ? "\(policy.appNames.count) selected app(s)" : nil].compactMap { $0 }.joined(separator: " and ")
        statusLabel.stringValue = !policy.hasActiveRules ? "Auto-allow is off. Alert history continues while Accessibility and app access are enabled."
            : controller.status["active"] as? Bool == true ? "Auto-allow is active for \(activeRules)."
            : "Auto-allow is waiting for app access, Accessibility, allowed prompt buttons, or pending password approval."
        let selection = runningApps.titleOfSelectedItem
        let appNames = Array(Set(NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && $0.processIdentifier != getpid() && $0.activationPolicy == .regular
        }.compactMap { $0.localizedName })).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        if runningApps.itemTitles != appNames {
            runningApps.removeAllItems(); runningApps.addItems(withTitles: appNames)
            if let selection { runningApps.selectItem(withTitle: selection) }
        }
        let selectedID = selectedRow?["id"] as? String
        rows = controller.history
        table.reloadData()
        if let selectedID, let index = rows.firstIndex(where: { $0["id"] as? String == selectedID }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        } else { table.deselectAll(nil) }
        showDetails()
    }

    private var selectedRow: [String: Any]? { rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = rows[row]
        let text: String
        switch tableColumn?.identifier.rawValue {
        case "time":
            let formatter = DateFormatter(); formatter.timeStyle = .medium
            text = formatter.string(from: Date(timeIntervalSince1970: item["time"] as? Double ?? 0))
        case "prompt":
            let title = item["title"] as? String ?? ""
            text = title.isEmpty ? (item["text"] as? [String] ?? []).joined(separator: " ") : title
        case "result": text = resultLabel(item)
        default: text = item["app_name"] as? String ?? ""
        }
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingTail; field.toolTip = text
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) { showDetails() }

    private func resultLabel(_ item: [String: Any]) -> String {
        switch item["status"] as? String {
        case "delivered": return "Pressed \(item["button"] as? String ?? "")"
        case "approving": return "Approving…"
        case "manual": return "Manual"
        default: return item["status"] as? String ?? "Unknown"
        }
    }

    private func showDetails() {
        guard let row = selectedRow else {
            details.string = "Select an alert to see its text, available buttons, and action."
            addFromHistory.isEnabled = false; return
        }
        addFromHistory.isEnabled = row["can_select_app"] as? Bool == true
        details.string = ([row["title"] as? String ?? ""] + (row["text"] as? [String] ?? []) + [
            "Buttons: \((row["buttons"] as? [String] ?? []).joined(separator: ", "))",
            row["rule"] as? String == "external_drive_access" ? "Rule: Global external drive access" : "",
            "Action: \(resultLabel(row)). \(row["message"] as? String ?? "")"
        ]).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    @objc private func applyNames() {
        controller.policy.configure(enabled: enabled.state == .on, appNames: names.string.components(separatedBy: .newlines))
        changed(); refresh(force: true)
    }

    private func add(_ appName: String, enable: Bool = false) {
        var values = names.string.components(separatedBy: .newlines)
        values.append(appName)
        controller.policy.configure(enabled: enable || enabled.state == .on, appNames: values)
        changed(); refresh(force: true)
    }

    @objc private func addRunningApp() { if let name = runningApps.titleOfSelectedItem { add(name) } }
    @objc private func addSelectedAlertApp() {
        guard let row = selectedRow, row["can_select_app"] as? Bool == true, let name = row["app_name"] as? String else { return }
        add(name, enable: true)
    }
    @objc private func disable() {
        controller.policy.disableAll()
        changed(); refresh(force: true)
    }
    @objc private func toggleExternalDrives() {
        controller.policy.setExternalDrivesEnabled(externalDrives.state == .on)
        changed(); refresh(force: true)
    }
    @objc private func done() { close() }
}
