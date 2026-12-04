# AIPromptBridge

[![Test, build, and publish](https://github.com/bj97301/AIPromptBridge/actions/workflows/build.yml/badge.svg)](https://github.com/bj97301/AIPromptBridge/actions/workflows/build.yml)

A small macOS menu bar app that lets AI agents and scripts **read alerts, press an exact button, and fill a password or text field through a local CLI**. It uses Apple's Accessibility APIs. Optional screen capture adds on-device OCR when a prompt is hard to inspect.

**This gives local software powerful control of your Mac.** A mistaken command can approve access, expose data, or trigger a destructive action. Read the [risk notice](RISK_NOTICE.md) and [license](LICENSE). The app requires an explicit acknowledgment before its CLI controls work. It is provided as is, without warranties, with liability limited as the license and applicable law permit.

## Install

**[Download a tested app build](https://github.com/bj97301/AIPromptBridge/releases)** for macOS 14 or later. Choose `arm64` for Apple Silicon or `x86_64` for Intel. Unzip it, keep the extracted folder together in a permanent location, quit older copies, and open `AIPromptBridge.app`. Python 3 is required for the CLI; Xcode is not needed for downloads.

Downloads are ad-hoc signed and **not notarized**. macOS may require you to use its **Open Anyway** approval. [Download, checksum, and first-open instructions](docs/DOWNLOADS.md).

To build from source instead, install **Python 3 and Xcode Command Line Tools**. Run `xcode-select --install` if the tools are missing.

```sh
git clone https://github.com/bj97301/AIPromptBridge.git
cd AIPromptBridge
python3 build.py
open AIPromptBridge.app
```

1. Read the notices, check the acknowledgment, and click **Enable AIPromptBridge**.
2. Click **Enable Accessibility** and enable the app in System Settings. Add `AIPromptBridge.app` with the + button if needed.
3. Enable **Screen Recording** only if you want live capture and OCR.
4. Open **Allowed actions…** to allow password input or capture/OCR. Ask-first is enabled for passwords by default.

The app stays in your menu bar. Run the CLI from the extracted or source folder; it starts the app when needed. Hover over buttons, checkboxes, and password fields for help. [Build and signing details](docs/BUILDING.md).

## Screenshots

The main window shows permissions, CLI examples, and setup controls.

![AIPromptBridge main window with Accessibility enabled and setup controls](docs/images/overview.jpg)

<details>
<summary>Allowed actions and the test dialog</summary>

Choose which actions your tools can request. This screenshot shows an example configuration; password input and capture are off, and ask-first is on, by default.

![Allowed actions for prompt buttons, manual input, saved passwords, ask-first, and capture](docs/images/allowed-actions.jpg)

Use the built-in test dialog with a made-up value to try button presses and hidden input.

![Harmless test dialog with a dummy access key field and Cancel and Continue buttons](docs/images/test-dialog.jpg)

</details>

## Use

To teach your AI apps how to use it, run:

```sh
./aipromptbridge skills list
./aipromptbridge skills install --all
```

This installs the skill for local Codex, Cursor, compatible ChatGPT desktop versions, Claude Code, and T3 Code's detected Claude profiles. OpenCode can discover the shared skill too. Use `skills install --target shared` for just the shared agents, or choose IDs from `skills list`. Start a new AI session afterward. Setup works before enabling computer control and preserves customized skills.

The app's **Install AI skill…** button offers the same installer. Use `skills install --folder /path/to/skills` for another compatible app, or `skills export --output ./aipromptbridge-skill.zip` for manual import. Web apps require their own setup; a skill alone cannot connect a cloud agent to your Mac. [Compatibility and details](docs/AI-SKILL.md).

```sh
./aipromptbridge status                 # Check setup and acknowledgment
./aipromptbridge scan                   # Find exposed dialogs and controls
./aipromptbridge press DIALOG_ID --button 'Continue'
./aipromptbridge press DIALOG_ID --button 'Cancel'
./aipromptbridge fill DIALOG_ID --field field-1 --secret-prompt
```

Copy the dialog and field IDs from `scan`. Password entry is hidden in the terminal. For a credential provider, pipe its output to `fill ... --secret-stdin`; never put a password in a shell command. Filling a field does **not** submit it. Scan again, then choose the exact button.

```sh
./aipromptbridge scan --app com.example.app
./aipromptbridge watch --interval 2
./aipromptbridge capture                       # OCR all displays
./aipromptbridge capture --output-dir ./capture-001
./aipromptbridge ocr /path/to/screenshot.png     # No Screen Recording needed
```

Commands return JSON. IDs last 60 seconds and are single-use. `delivered` means the app accepted the request, not that the operation finished. Inspect fresh state before retrying a timeout. System prompts may belong to a macOS helper rather than the requesting app, so try an unfiltered scan if an app-specific scan is empty.

## Choose allowed actions

Open **Allowed actions…** to enable prompt buttons, manual password/text input, saved-password input, or screenshots/OCR separately. Input and capture are off by default. These limits are enforced inside the app, including for direct socket requests.

Enabling manual input offers to save a password in **macOS Keychain**. Saving is optional. **Ask me before each password use** is on by default for both manual and saved input. The app shows the target and requires **Allow once**; the CLI waits and cannot approve itself.

```sh
./aipromptbridge fill DIALOG_ID --field field-1 --secret-prompt  # Manual, hidden input
./aipromptbridge fill DIALOG_ID --field field-1 --saved          # App reads Keychain
```

Saved input is limited to secure fields, and the password is never returned to the CLI. Manage or delete it in **Allowed actions…**. Filling and submitting remain separate actions. [Password and approval details](docs/PASSWORDS.md).

## Auto-allow by app name

**Auto-allow external drive access for all apps** is on by default. It presses Allow on macOS removable-volume file-access requests from any app, including Python, regardless of the selected app-name list. It recognizes the system request text and the unique Allow/Don't Allow controls. Other permission types continue to use app-name rules.

Open **Auto-allow & alert history…** from the menu bar. Choose a running app, enter displayed names one per line, or select an alert and choose **Auto-allow selected app**. Enable the switch to approve recognized positive buttons automatically. Rules use displayed names, so replacing a binary or changing a bundle ID does not change a rule while the name stays the same.

AI agents and scripts can configure the same mode:

```sh
./aipromptbridge auto-allow external-drives enable   # Global rule, already on by default
./aipromptbridge auto-allow external-drives disable  # Opt out of the global rule
./aipromptbridge auto-allow enable --app-name 'Virtual Rideout'
./aipromptbridge auto-allow enable --app-name 'Another App'  # Adds to the saved list
./aipromptbridge auto-allow status
./aipromptbridge auto-allow history
./aipromptbridge auto-allow open
./aipromptbridge auto-allow remove --app-name 'Another App'
./aipromptbridge auto-allow disable
```

Matching ignores capitalization and surrounding whitespace and otherwise requires the exact name. System-helper prompts match when an English requester phrase explicitly names a selected app, such as **“Virtual Rideout” would like to access the microphone**. Another app mentioning that name in its dialog does not match. An app using the same displayed name does match; this is a convenience rule rather than an identity check.

The mode recognizes Allow, Always Allow, Allow Once, OK, Continue, Yes, Open, and other listed approval labels. It prefers lasting permission when offered. Unknown labels, ambiguous or disabled controls, and dialogs with password or text fields stay manual. It uses the same fresh-dialog revalidation as CLI button presses and does not repeatedly press an unchanged dialog after an attempted action.

The external-drive rule starts on; app-name rules start off. Automatic delivery requires acknowledgment, Accessibility, and allowed prompt buttons. It runs while AIPromptBridge is open; no agent or terminal watcher needs to stay running. **Pause CLI access** and `auto-allow disable` stop both global and app-name approvals. Disabling either rule is available even when paused. Turning the global rule off preserves app-name rules, which may still approve a selected app's drive prompt. New target builds can still trigger macOS permission prompts of their own.

The history records the latest 100 detected alerts and their automatic action results, including alerts left for manual action. It contains visible static text, never field values, stays in memory, and clears when AIPromptBridge quits. Background inspection rotates through running apps; custom or protected prompts may be missing. `delivered` means a button press was accepted, so verify the app's resulting state.

## Slow or unresponsive apps

Automatic approvals and manual scans use separate background accessibility queues. A manual desktop scan cannot hold up automatic approvals or the app's status and disable commands. System permission helpers are inspected before unrelated apps.

Reads of every accessibility object, including child buttons and text, get a timeout of at most 150 ms, bounded by the remaining scan budget. Button delivery and field writes allow up to one second for the target's action handler to return. Automatic scans allow at most 600 ms per app and briefly skip timed-out apps. Incomplete reads never produce actionable dialog tickets. Polls do not overlap, and changing permissions or rules cancels queued actions before delivery. Status includes the current scan wait and the last scan duration.

These limits reduce delays when apps are busy. They cannot press a button while WindowServer or the permission dialog itself is completely deadlocked. Timed-out button delivery stays unverified and is not automatically retried.

## Limits and stopping

System alerts and password prompts are supported when macOS exposes their buttons and writable fields through Accessibility. System apps are not excluded. You can enter a password manually or use the app's saved Keychain password in an exposed secure field, then scan again and press the exact confirmation button.

Support depends on the individual prompt. Some controls are hidden from Accessibility or refuse its actions. The current build cannot operate those controls. Screenshots and OCR currently provide inspection only; coordinate clicking and simulated keyboard input are not implemented.

A local test on macOS 26.6.2 successfully authenticated to System Settings' Date & Time sheet using a real password saved in Keychain. The CLI filled the secure field and pressed Unlock; automatic time zone changed from on to off, then was restored to on with the time zone unchanged. The password was never returned to the CLI. [Test coverage](docs/TESTING.md).

The app runs locally and connects to your existing AI agent or script; it does not include a cloud service or model. Other processes running as your user can use the socket after acknowledgment, so connect only tools you trust.

Use **Pause CLI access** in the app to block new requests, or quit it. Revoke Accessibility and Screen Recording in System Settings when no longer needed. [Security details](SECURITY.md) · [Command reference](docs/CLI.md) · [Tests](docs/TESTING.md).

## Report a bug

Choose **Report a bug…** in the app or [open a GitHub issue](https://github.com/bj97301/AIPromptBridge/issues/new). Include your macOS version, steps to reproduce, and what you expected to happen. Reports are public, so remove passwords and private information. Report security vulnerabilities through [private reporting](SECURITY.md#report-a-vulnerability).

Licensed under [Apache 2.0](LICENSE). Copyright 2026 Bryan Joseph and contributors. An acknowledgment cannot waive rights or liabilities that the law makes non-waivable.
