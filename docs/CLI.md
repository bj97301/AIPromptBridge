# CLI reference

Run `./aipromptbridge --help` for arguments. Commands return JSON, except usage help. `accept` and `reject` are aliases for `press`; an exact `--button` label is still required.

| Command | Purpose |
| --- | --- |
| `status` | App version, permissions, and acknowledgment state |
| `open` | Show the app's setup window |
| `risks` | Read the bundled notice, license, and acknowledgment state |
| `apps` | List running apps and process IDs |
| `auto-allow external-drives enable` / `disable` | Turn the default-on global external-drive access rule on or off |
| `auto-allow enable [--app-name NAME ...]` | Enable saved name rules and add selected displayed app names |
| `auto-allow remove --app-name NAME [--app-name NAME]` | Remove app names; an empty list disables app-name approvals |
| `auto-allow disable` | Stop both global and app-name approvals and retain saved names |
| `auto-allow status`, `auto-allow history`, `auto-allow open` | Inspect rules, read recent alerts, or open the app picker and history |
| `scan [--app BUNDLE_ID \| --pid PID]` | Inspect exposed sheets and dialogs |
| `watch [--app BUNDLE_ID \| --pid PID] [--interval 2]` | Report changes and refresh expiring IDs |
| `press ID --button 'Exact label'` | Press one enabled, uniquely labeled button |
| `fill ID --field field-1 --secret-prompt` | Prompt for hidden field input |
| `fill ID --field field-1 --secret-stdin` | Read field input from a pipe |
| `fill ID --field field-1 --saved` | Ask the app to fill a secure field from Keychain |
| `skills list` | List detected skill destinations with stable target IDs |
| `skills install --all` | Install or update the skill in all detected destinations |
| `skills install --target ID [--target ID]` | Install in selected destinations from the list |
| `skills install --folder PATH` | Add `aipromptbridge` inside an explicit skills directory |
| `skills export --output NEW_ZIP` | Export the portable skill without overwriting a file |
| `capture [--display ID] [--output-dir NEW_FOLDER]` | Capture and OCR displays; optionally save PNGs |
| `ocr IMAGE` | OCR an existing image, up to 32 MiB |
| `demo show`, `demo scan`, `demo result` | Operate a harmless built-in test dialog |
| `demo press ID --button Continue` | Press a button in the test dialog |
| `demo fill ID --field field-1 --secret-stdin` | Fill the test dialog with a dummy value |

Before acknowledgment, only `status`, `open`, `risks`, `auto-allow status`, `auto-allow disable`, `auto-allow external-drives disable`, skill setup commands, and polling/cancellation of an existing approval are available. The gate is enforced by the app, not just the CLI. Review and accept in the app's UI; there is no remote acknowledgment command. Pause CLI access disables auto-allow and removes the saved receipt and invalidates outstanding dialog IDs and pending password input.

Skill setup shares the GUI installer and preserves edited copies. `skills install` returns `partial_failure` and exit code 1 if any selected destination was skipped or failed. It does not enable computer control or change password settings. [Installer details](AI-SKILL.md).

`status.allowed_operations` reports `buttons`, `manual_input`, `saved_password`, `capture`, and `ask_before_password`. Disabled actions return `operation_not_allowed` before collecting manual input. Saved input sends `source: saved` with no `secret` value. The native app independently checks both the policy and source. [Password approvals](PASSWORDS.md) require Allow once in the app by default; the CLI waits automatically and returns one final JSON response. Denied or expired approvals return `approval_denied` or `expired` without typing. There is no CLI approval command.

`scan` reports the owner app, static text, controls, field capabilities, and inspection coverage. Editable field contents are omitted. An empty result is not proof that no prompt exists. Some prompts are owned by `com.apple.UserNotificationCenter` or another system helper.

IDs expire after 60 seconds and an attempted action consumes the selected ID. Rescan after a field update before pressing a submission button. Watch mode refreshes unchanged IDs every 45 seconds. There is no global accept-all mode or mutation retry.

`delivered` means the target accepted the request. `unverified` means the outcome is uncertain. `permission_required`, `acknowledgment_required`, and `user_interaction_required` name missing prerequisites. If the target exits before replying, an action may occur even when the result is uncertain.

Exit codes: 0 for `ok` or `delivered`; 1 for failure or uncertainty; 2 for invalid CLI arguments; 130 for interruption.

Capture directories must be new and have an existing parent. Saved PNGs have mode 0600 inside a mode-0700 directory. OCR coordinates use a top-left origin. Live captures use global display coordinates; existing images use image pixels. OCR text is not a trusted control identity.

## Auto-allow

The **external-drive** rule is enabled by default and approves macOS removable-volume file access for all requesting apps, regardless of the name list. `auto-allow external-drives enable` and `auto-allow external-drives disable` control it. Both rules share acknowledgment, Accessibility, and allowed prompt-button requirements. Disabling does not require button permission or acknowledgment.

`status.auto_allow.external_drives_enabled` reports the global setting, `external_drives_active` reports whether it can currently deliver, and `app_rules_enabled` reports the independent name-rule setting. `enabled` and `active` describe the combined mode. `auto-allow disable` and Pause stop both rules and preserve opt-outs across restarts. History includes `rule: external_drive_access` for globally approved alerts.

`auto-allow enable --app-name 'Virtual Rideout'` adds that displayed name to the saved list and enables automatic approval. Repeat `--app-name` for multiple apps. Without names, enable resumes an existing nonempty list. Matching is case-insensitive and does not depend on target paths, signatures, bundle IDs, or PIDs. Native enable requests also require allowed prompt buttons. `status.auto_allow` reports configured names, active state, recognized labels, and recent alerts.

`auto-allow history` returns the latest 100 detected alerts and action results, held in memory until the app quits. Editable field contents are never recorded. `auto-allow open` shows the running-app picker, editable names, and alert history.

The app polls while running, selects recognized approval buttons, and revalidates each live dialog before pressing. Password/text forms, unknown labels, and ambiguous controls stay manual. System-helper prompts require explicit English requester text. The external-drive sentence matches globally; other prompts require the selected app name. Name rules also match another app with the same displayed name. [Mode details](../README.md#auto-allow-by-app-name).

### Scan responsiveness

`status.auto_allow` includes `scanning`, `scan_wait_seconds`, `last_scan_finished_at`, and `last_scan_duration_seconds`. A long scan wait means discovery has not returned; an active rule is not proof that a prompt was inspected or approved. Scan coverage may report `partial`, `unavailable`, or `cooldown`. Do not treat these as proof that a dialog closed or retry an uncertain button action.
