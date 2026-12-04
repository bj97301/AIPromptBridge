import AppKit
import ApplicationServices
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate {
    let server = LocalServer()
    let accessibility = AccessibilityExecutor(label: "io.github.bj97301.aipromptbridge.manual-ax")
    let automaticAccessibility = AccessibilityExecutor(label: "io.github.bj97301.aipromptbridge.automatic-ax")
    let manualEpoch = RequestEpoch()
    let automaticEpoch = RequestEpoch()
    private var automaticAuthorization: Data?
    let capture = ScreenCapture()
    let consent = ConsentPolicy()
    let policy = OperationPolicy()
    let autoAllowPolicy = AutoAllowPolicy()
    lazy var autoAllow = AutoAllowController(policy: autoAllowPolicy,
        scanAsync: { [unowned self] reply in automaticAccessibility.scanForAutoAllow(appNames: autoAllowPolicy.appNames, reply: reply) },
        press: { [unowned self] request, reply in
            refreshAuthorization()
            guard consent.isAccepted, policy.denial(for: request) == nil, passwordRequests.pending == nil else {
                reply(failure("operation_not_allowed", "Automatic approval is no longer authorized.")); return
            }
            automaticAccessibility.press(request, permitted: automaticEpoch.permit(), reply: reply)
        },
        canRun: { [unowned self] in consent.isAccepted && policy.allows(.buttons) && AXIsProcessTrusted() && passwordRequests.pending == nil },
        canObserve: { [unowned self] in consent.isAccepted && AXIsProcessTrusted() })
    var autoAllowWindow: AutoAllowWindowController?
    let passwordStore = KeychainPasswordStore()
    lazy var passwordRequests = PasswordRequests(policy: policy, store: passwordStore, consent: { [weak self] in self?.consent.isAccepted == true })
    var allowedActions: AllowedActionsController?
    var passwordApproval: PasswordApprovalController?
    var acknowledgmentCheckbox: NSButton?
    var enableButton: NSButton?
    var skillSetup: SkillSetupController?
    var window: NSWindow!
    var statusItem: NSStatusItem!
    var permissionLabel: NSTextField!
    var timer: Timer?
    var demo: NSAlert?
    var demoField: NSSecureTextField?
    var demoID: String?
    var demoExpires = Date.distantPast
    var demoResult: JSON = ["status": "ok", "result": "not_run"]
    var demoGeneration = UUID().uuidString

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            server.handle = { [weak self] request, reply in self?.handle(request, reply: reply) }
            try server.start()
        } catch {
            fputs("AIPromptBridge: \(error.localizedDescription)\n", stderr)
            NSApp.terminate(nil)
            return
        }
        buildMenu()
        buildWindow()
        timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.refresh()
            self?.autoAllow.tick()
        }
        RunLoop.main.add(timer!, forMode: .common)
        if !CommandLine.arguments.contains("--background") { showWindow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showWindow(); return true }

    func buildMenu() {
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About AIPromptBridge", action: #selector(showWindow), keyEquivalent: "")
        appMenu.addItem(withTitle: "Allowed actions…", action: #selector(showAllowedActions), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "Auto-allow & alert history…", action: #selector(showAutoAllow), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "Install AI skill…", action: #selector(installSkill), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "Report a bug…", action: #selector(reportBug), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit AIPromptBridge", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let top = NSMenuItem()
        top.submenu = appMenu
        main.addItem(top)
        let edit = NSMenuItem()
        edit.title = "Edit"
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.submenu = editMenu
        main.addItem(edit)
        AppHelp.apply(to: main)
        NSApp.mainMenu = main
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: AppBrand.symbolName, accessibilityDescription: "AIPromptBridge")
        statusItem.button?.withHelp("AIPromptBridge: open setup, choose allowed actions, install the AI skill, or pause CLI access.")
        let menu = NSMenu()
        menu.addItem(withTitle: "Open AIPromptBridge", action: #selector(showWindow), keyEquivalent: "")
        menu.addItem(withTitle: "Allowed actions…", action: #selector(showAllowedActions), keyEquivalent: "")
        menu.addItem(withTitle: "Auto-allow & alert history…", action: #selector(showAutoAllow), keyEquivalent: "")
        menu.addItem(withTitle: "Install AI skill…", action: #selector(installSkill), keyEquivalent: "")
        menu.addItem(withTitle: "Show test dialog", action: #selector(showDemoFromUI), keyEquivalent: "")
        menu.addItem(withTitle: "Pause CLI access", action: #selector(pauseAccess), keyEquivalent: "")
        menu.addItem(withTitle: "Report a bug…", action: #selector(reportBug), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        for item in menu.items { if item.action != #selector(NSApplication.terminate(_:)) { item.target = self } }
        AppHelp.apply(to: menu)
        statusItem.menu = menu
    }

    func buildWindow() {
        if window == nil {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 620), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.center()
        }
        window.title = "AIPromptBridge"
        window.isReleasedWhenClosed = false
        window.contentView = NSView()
        permissionLabel = nil
        acknowledgmentCheckbox = nil
        enableButton = nil
        if !consent.isAccepted { buildRiskWindow(); return }
        window.setContentSize(NSSize(width: 680, height: 620))
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -32),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 30)
        ])
        func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: text)
            field.font = .systemFont(ofSize: size, weight: weight)
            field.isSelectable = true
            field.preferredMaxLayoutWidth = 616
            field.widthAnchor.constraint(equalToConstant: 616).isActive = true
            return field
        }
        stack.addArrangedSubview(label("Dialogs, from your terminal.", size: 27, weight: .semibold))
        stack.addArrangedSubview(label("Inspect app alerts, choose an exact button, or fill an exposed field. AIPromptBridge runs locally in your menu bar.", size: 14))
        permissionLabel = label("", size: 13, weight: .medium)
        stack.addArrangedSubview(permissionLabel)
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 12
        buttons.addArrangedSubview(NSButton(title: "Enable Accessibility…", target: self, action: #selector(openAccessibility))
            .withHelp("Open macOS Accessibility settings so you can allow this app to inspect dialogs and use their exposed controls."))
        buttons.addArrangedSubview(NSButton(title: "Enable Screen Recording…", target: self, action: #selector(openScreenRecording))
            .withHelp("Request optional macOS Screen Recording access for live screenshots and OCR. Captures also need to be allowed in this app."))
        stack.addArrangedSubview(buttons)
        let commands = label("./aipromptbridge scan\n./aipromptbridge press ID --button 'Continue'\n./aipromptbridge fill ID --field field-1 --secret-prompt\n./aipromptbridge capture", size: 13)
        commands.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        commands.textColor = .secondaryLabelColor
        stack.addArrangedSubview(commands)
        stack.addArrangedSubview(label("Enable Accessibility to inspect and act on other apps. Screen Recording is optional and adds full-display capture with local text recognition.", size: 13))
        stack.addArrangedSubview(label("Some system prompts require direct interaction. Passwords are never read back. Captures happen only when requested.", size: 13))
        stack.addArrangedSubview(setupButtons())
        let utilities = NSStackView()
        utilities.orientation = .horizontal
        utilities.spacing = 12
        utilities.addArrangedSubview(NSButton(title: "Show test dialog", target: self, action: #selector(showDemoFromUI)).withHelp(AppHelp.demo))
        utilities.addArrangedSubview(NSButton(title: "Pause CLI access", target: self, action: #selector(pauseAccess)).withHelp(AppHelp.pause))
        utilities.addArrangedSubview(NSButton(title: "Report a bug…", target: self, action: #selector(reportBug)).withHelp(AppHelp.bug))
        stack.addArrangedSubview(utilities)
        refresh()
    }

    func buildRiskWindow() {
        window.setContentSize(NSSize(width: 740, height: 760))
        let content = window.contentView!
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24)
        ])
        func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: text)
            field.font = .systemFont(ofSize: size, weight: weight)
            field.preferredMaxLayoutWidth = 684
            field.widthAnchor.constraint(equalToConstant: 684).isActive = true
            return field
        }
        stack.addArrangedSubview(label("Before you enable computer control", size: 25, weight: .semibold))
        stack.addArrangedSubview(label("Local agents and scripts can press buttons and enter text in other apps. Mistakes can expose information, approve access, or cause loss. Review the risk notice and license before continuing.", size: 14))
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 668, height: 440))
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.font = .systemFont(ofSize: 13)
        text.textContainerInset = NSSize(width: 12, height: 12)
        text.textContainer?.widthTracksTextView = true
        text.autoresizingMask = .width
        text.isVerticallyResizable = true
        text.minSize = NSSize(width: 0, height: 440)
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.string = consent.available ? consent.notice : "The bundled license or risk notice is missing or invalid. Rebuild the app from the complete repository. CLI controls remain disabled."
        scroll.documentView = text
        scroll.widthAnchor.constraint(equalToConstant: 684).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 420).isActive = true
        stack.addArrangedSubview(scroll)
        let checkbox = NSButton(checkboxWithTitle: "I have read the notices and accept the risks and liability limitations.", target: self, action: #selector(acknowledgmentChanged))
            .withHelp("Check after reading the notice and license. Then choose Enable AIPromptBridge to record your acknowledgment on this Mac.")
        checkbox.state = .off
        checkbox.isEnabled = consent.available
        acknowledgmentCheckbox = checkbox
        stack.addArrangedSubview(checkbox)
        stack.addArrangedSubview(label("Provided AS IS, without warranties. Applicable law may limit liability exclusions. Your acknowledgment is stored only on this Mac.", size: 12))
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 12
        buttons.addArrangedSubview(NSButton(title: "Read license…", target: self, action: #selector(readLicense))
            .withHelp("Read the complete bundled Apache 2.0 license before deciding whether to enable the app."))
        let enable = NSButton(title: "Enable AIPromptBridge", target: self, action: #selector(acceptRisks))
            .withHelp("Record your acknowledgment and enable the allowed CLI operations. Read the notices and check the acknowledgment first.")
        enable.isEnabled = false
        enableButton = enable
        buttons.addArrangedSubview(enable)
        buttons.addArrangedSubview(NSButton(title: "Report a bug…", target: self, action: #selector(reportBug)).withHelp(AppHelp.bug))
        buttons.addArrangedSubview(NSButton(title: "Quit", target: NSApp, action: #selector(NSApplication.terminate(_:))).withHelp(AppHelp.quit))
        stack.addArrangedSubview(buttons)
        stack.addArrangedSubview(setupButtons())
    }

    func setupButtons() -> NSStackView {
        let buttons = NSStackView()
        buttons.spacing = 12
        buttons.addArrangedSubview(NSButton(title: "Allowed actions…", target: self, action: #selector(showAllowedActions)).withHelp(AppHelp.allowed))
        buttons.addArrangedSubview(NSButton(title: "Auto-allow & history…", target: self, action: #selector(showAutoAllow)).withHelp(AppHelp.autoAllow))
        buttons.addArrangedSubview(NSButton(title: "Install AI skill…", target: self, action: #selector(installSkill)).withHelp(AppHelp.skills))
        return buttons
    }

    @objc func acknowledgmentChanged() {
        enableButton?.isEnabled = consent.available && acknowledgmentCheckbox?.state == .on
    }

    @objc func acceptRisks() {
        guard acknowledgmentCheckbox?.state == .on, consent.recordAcknowledgment() else { return }
        buildWindow()
        showWindow()
    }

    @objc func pauseAccess() {
        autoAllowPolicy.disableAll()
        consent.revoke()
        accessChanged()
        buildWindow()
        showWindow()
    }

    @objc func readLicense() {
        let alert = NSAlert()
        alert.messageText = "Apache License 2.0"
        alert.informativeText = "Review the complete license, including Sections 7 and 8 on warranty, risk, and liability."
        alert.addButton(withTitle: "Done").withHelp("Close the license and return to setup without changing your acknowledgment.")
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 620, height: 420))
        scroll.hasVerticalScroller = true
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 420))
        text.isEditable = false
        text.isSelectable = true
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.isVerticallyResizable = true
        text.textContainer?.widthTracksTextView = true
        text.autoresizingMask = .width
        text.string = consent.license.isEmpty ? "Bundled license unavailable." : consent.license
        scroll.documentView = text
        alert.accessoryView = scroll
        alert.beginSheetModal(for: window)
    }

    func refresh() {
        refreshAuthorization()
        permissionLabel?.stringValue = "Accessibility: \(AXIsProcessTrusted() ? "enabled" : "needs setup")     Screen Recording: \(CGPreflightScreenCaptureAccess() ? "enabled" : "optional, not enabled")"
        passwordRequests.expire()
        if passwordRequests.pending == nil { passwordApproval?.dismiss(); passwordApproval = nil }
        if autoAllowWindow?.window?.isVisible == true { autoAllowWindow?.refresh() }
    }

    func refreshAuthorization() {
        let state: JSON = ["consent": consent.isAccepted, "buttons": policy.allows(.buttons),
                           "pending_password": passwordRequests.pending != nil, "rules": autoAllowPolicy.status]
        let snapshot = try? JSONSerialization.data(withJSONObject: state, options: [.sortedKeys])
        if snapshot != automaticAuthorization {
            automaticEpoch.invalidate()
            automaticAuthorization = snapshot
        }
    }

    func accessChanged() {
        manualEpoch.invalidate(); automaticEpoch.invalidate()
        policy.invalidate()
        passwordRequests.invalidate()
        passwordApproval?.dismiss(); passwordApproval = nil
        accessibility.invalidateTickets(); automaticAccessibility.invalidateTickets(); demoID = nil
        refresh()
    }

    @objc func showAllowedActions() {
        if allowedActions == nil {
            allowedActions = AllowedActionsController(policy: policy, store: passwordStore, changed: { [weak self] in self?.accessChanged() })
        }
        allowedActions?.refresh()
        allowedActions?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func showAutoAllow() {
        if autoAllowWindow == nil {
            autoAllowWindow = AutoAllowWindowController(controller: autoAllow, changed: { [weak self] in self?.refresh() })
        }
        autoAllowWindow?.refresh()
        autoAllowWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        refresh()
    }

    @objc func reportBug() {
        NSWorkspace.shared.open(URL(string: "https://github.com/bj97301/AIPromptBridge/issues/new")!)
    }

    @objc func installSkill() {
        guard let resources = Bundle.main.resourceURL else { return }
        skillSetup?.close()
        skillSetup = SkillSetupController(resources: resources, app: Bundle.main.bundleURL)
        skillSetup?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func openAccessibility() {
        guard consent.isAccepted else { showWindow(); return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc func openScreenRecording() {
        guard consent.isAccepted else { showWindow(); return }
        _ = CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    @objc func showDemoFromUI() { _ = showDemo(password: true) }

    func showDemo(password: Bool) -> JSON {
        guard consent.isAccepted else { showWindow(); return failure("acknowledgment_required", "Review and acknowledge the notices in the app first.") }
        if demo != nil { return failure("already_open", "Close the current test dialog first.") }
        let alert = NSAlert()
        alert.messageText = "AIPromptBridge test dialog"
        alert.informativeText = password ? "Use a dummy access key to test hidden input, then choose Continue or Cancel. This does not sign in or change settings." : "Choose Continue or Cancel through the CLI. This does not change settings."
        alert.addButton(withTitle: "Continue").withHelp("Finish the harmless test with Continue. This does not sign in or change settings.")
        alert.addButton(withTitle: "Cancel").withHelp("Close the harmless test with Cancel and discard any dummy input.")
        if password {
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
            field.placeholderString = "Dummy access key"
            field.setAccessibilityLabel("Dummy access key")
            field.withHelp("Use a made-up value to test hidden input. Do not enter a real password in this test dialog.")
            alert.accessoryView = field
            demoField = field
        }
        demo = alert
        demoGeneration = UUID().uuidString
        demoID = nil
        demoResult = ["status": "ok", "result": "open"]
        showWindow()
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self = self else { return }
            self.demoResult = ["status": "ok", "result": response == .alertFirstButtonReturn ? "continued" : "cancelled",
                               "field_was_nonempty": !(self.demoField?.stringValue.isEmpty ?? true), "secret_returned": false]
            self.demoField?.stringValue = ""
            self.demoField = nil
            self.demo = nil
            self.demoID = nil
        }
        return ["status": "ok", "message": "Test dialog is open."]
    }

    func demoScan() -> JSON {
        guard let alert = demo else { return ["status": "ok", "dialogs": []] }
        let id = UUID().uuidString.lowercased()
        demoID = id
        demoExpires = Date().addingTimeInterval(60)
        var fields: [JSON] = []
        if demoField != nil { fields.append(["id": "field-1", "label": "Dummy access key", "secure": true, "enabled": true, "writable": true]) }
        return ["status": "ok", "dialogs": [["id": id, "source": "self_test", "title": alert.messageText,
                  "text": [alert.informativeText], "fingerprint": demoGeneration, "expires_at": demoExpires.timeIntervalSince1970,
                  "buttons": alert.buttons.enumerated().map { ["id": "button-\($0.offset + 1)", "label": $0.element.title, "enabled": $0.element.isEnabled] }, "fields": fields]],
                "note": "Self-test uses actual AppKit controls inside AIPromptBridge. It does not test cross-app Accessibility." ]
    }

    func demoAction(_ request: JSON, reply: @escaping (JSON) -> Void) {
        guard let id = request["id"] as? String, id == demoID, demoExpires > Date(), let alert = demo else {
            reply(failure("stale", "Test dialog ID is expired, used, or unknown. Run demo scan again.")); return
        }
        demoID = nil
        guard let label = request["button"] as? String, let button = alert.buttons.first(where: { $0.title == label }) else {
            reply(failure("not_found", "Button label does not match.")); return
        }
        button.performClick(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in reply(self?.demoResult ?? [:]) }
    }

    func prepareDemoInput(_ request: JSON) throws -> PreparedPasswordInput {
        guard let id = request["id"] as? String, id == demoID, demoExpires > Date(), demo != nil else {
            throw BridgeInputError("stale", "Test dialog ID is expired, used, or unknown. Run demo scan again.")
        }
        demoID = nil
        guard request["field"] as? String == "field-1", let field = demoField else {
            throw BridgeInputError("not_found", "Choose field-1 in a test dialog with a dummy password field.")
        }
        let generation = demoGeneration
        let expires = min(demoExpires, Date(timeIntervalSince1970: request["deadline"] as? Double ?? 0))
        let validate: () -> JSON? = { [weak self, weak field] in
            guard let self, let field, self.demo != nil, self.demoGeneration == generation,
                  self.demoField === field, expires > Date() else {
                return failure("stale", "The test dialog changed, closed, or expired. Scan again.")
            }
            return nil
        }
        return PreparedPasswordInput(target: "AIPromptBridge test dialog\nField: Dummy access key", secure: true,
                                     expires: expires, validate: validate, apply: { [weak field] secret in
            if let invalid = validate() { return invalid }
            field?.stringValue = secret
            return ["status": "delivered", "secret_returned": false]
        })
    }

    func fill(_ request: JSON) -> JSON {
        do {
            let target = try prepareDemoInput(request)
            let result = passwordRequests.start(request, target: target)
            if result["status"] as? String == "approval_required", let pending = passwordRequests.pending {
                passwordApproval = PasswordApprovalController(request: pending) { [weak self] allow in
                    self?.passwordRequests.decide(pending.id, allow: allow)
                }
                passwordApproval?.showWindow(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
            return result
        } catch let error as BridgeInputError { return error.response }
        catch { return failure("invalid_request", "The password request could not be prepared.") }
    }

    func fillExternal(_ request: JSON, reply: @escaping (JSON) -> Void) {
        let permitted = manualEpoch.permit()
        accessibility.prepareInput(request, permitted: permitted) { [weak self] result in
            guard let self else { return }
            guard permitted(), consent.isAccepted, policy.denial(for: request) == nil else {
                reply(failure("operation_not_allowed", "Input authorization changed.")); return
            }
            switch result {
            case .failure(let error as BridgeInputError): reply(error.response)
            case .failure: reply(failure("invalid_request", "The password request could not be prepared."))
            case .success(let target):
                let response = passwordRequests.start(request, target: target)
                refreshAuthorization()
                if response["status"] as? String == "approval_required", let pending = passwordRequests.pending {
                    passwordApproval = PasswordApprovalController(request: pending) { [weak self] allow in
                        self?.passwordRequests.decide(pending.id, allow: allow)
                    }
                    passwordApproval?.showWindow(nil)
                    NSApp.activate(ignoringOtherApps: true)
                }
                reply(response)
            }
        }
    }

    var savedPasswordStatus: JSON {
        do { return ["saved": try passwordStore.isSaved(), "storage": "macos_keychain"] }
        catch { return ["saved": NSNull(), "storage": "macos_keychain", "status": "unavailable"] }
    }

    func handle(_ request: JSON, reply: @escaping (JSON) -> Void) {
        let op = request["op"] as? String ?? ""
        let disablingExternalDrives = op == "auto-allow.external-drives" && request["enabled"] as? Bool == false
        if !["status", "open", "risks", "approval.result", "approval.cancel", "auto-allow.status", "auto-allow.disable"].contains(op), !disablingExternalDrives,
           !SkillCommands.operations.contains(op), !consent.isAccepted {
            reply(failure("acknowledgment_required", "Open AIPromptBridge, review the risk notice and license, and explicitly acknowledge them before using CLI controls.", extra: ["acknowledgment": consent.status]))
            return
        }
        if let denied = policy.denial(for: request) { reply(denied); return }
        switch op {
        case "status": reply(["status": "ok", "version": "0.1.0", "pid": getpid(), "bundle_id": bridgeID,
                              "accessibility": AXIsProcessTrusted(), "screen_recording": CGPreflightScreenCaptureAccess(),
                              "acknowledgment": consent.status,
                              "allowed_operations": policy.status, "saved_password": savedPasswordStatus,
                              "auto_allow": autoAllow.status,
                              "transport": "unix_socket", "socket": socketPath, "password_input": "write_only_supported_ax_fields"])
        case "open": showWindow(); reply(["status": "ok"])
        case "risks": reply(["status": "ok", "notice": consent.notice, "license": consent.license, "acknowledgment": consent.status])
        case "skills.list", "skills.install", "skills.export":
            guard let resources = Bundle.main.resourceURL else {
                reply(failure("install_failed", "App resources are unavailable. Rebuild the app.")); return
            }
            let installer = SkillInstaller(payload: resources.appendingPathComponent("aipromptbridge-skill"), app: Bundle.main.bundleURL)
            reply(SkillCommands(installer: installer).handle(request))
        case "apps": accessibility.apps(reply: reply)
        case "auto-allow.status": reply(["status": "ok", "auto_allow": autoAllow.status])
        case "auto-allow.history": reply(["status": "ok", "alerts": autoAllow.history])
        case "auto-allow.open": showAutoAllow(); reply(["status": "ok"])
        case "auto-allow.external-drives":
            guard let value = request["enabled"] as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else {
                reply(failure("invalid_request", "Choose true or false for external-drive approvals.")); return
            }
            autoAllowPolicy.setExternalDrivesEnabled(value.boolValue)
            refresh()
            reply(["status": "ok", "auto_allow": autoAllow.status])
        case "auto-allow.enable", "auto-allow.remove", "auto-allow.disable":
            if request["app_names"] != nil && !(request["app_names"] is [String]) {
                reply(failure("invalid_request", "App names must be a list of displayed names.")); return
            }
            let names = request["app_names"] as? [String] ?? []
            guard names.count <= 100, names.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 512 && !$0.contains("\n") && !$0.contains("\r") }) else {
                reply(failure("invalid_request", "Choose up to 100 nonempty app names, at most 512 bytes each.")); return
            }
            var configured = autoAllowPolicy.appNames
            if op == "auto-allow.enable" {
                configured += names
                guard !configured.isEmpty else {
                    reply(failure("invalid_request", "Select an app with --app-name, such as 'Virtual Rideout'.")); return
                }
            } else if op == "auto-allow.remove" {
                guard !names.isEmpty else { reply(failure("invalid_request", "Select an app name to remove.")); return }
                let removed = Set(names.map { AutoAllowPolicy.normalized($0) })
                configured.removeAll { removed.contains(AutoAllowPolicy.normalized($0)) }
            }
            if op == "auto-allow.disable" { autoAllowPolicy.disableAll() }
            else { autoAllowPolicy.configure(enabled: op == "auto-allow.enable" || autoAllowPolicy.enabled, appNames: configured) }
            refresh()
            reply(["status": "ok", "auto_allow": autoAllow.status])
        case "scan": accessibility.scan(request, reply: reply)
        case "press": accessibility.press(request, permitted: manualEpoch.permit(), reply: reply)
        case "fill": fillExternal(request, reply: reply)
        case "demo.fill": reply(fill(request)); refreshAuthorization()
        case "capture": capture.capture(request, reply: reply)
        case "ocr": capture.ocr(request, reply: reply)
        case "demo.show": reply(showDemo(password: request["password"] as? Bool ?? true))
        case "demo.scan": reply(demoScan())
        case "demo.press": demoAction(request, reply: reply)
        case "demo.result": reply(demoResult)
        case "approval.result": reply(passwordRequests.result(request["id"] as? String ?? ""))
        case "approval.cancel":
            reply(passwordRequests.cancel(request["id"] as? String ?? ""))
            refresh()
        default: reply(failure("invalid_request", "Unknown operation."))
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
