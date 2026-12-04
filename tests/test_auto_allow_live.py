#!/usr/bin/env python3
"""Verify installed name rules with harmless native alerts, including a replacement build.
Uses no credentials; adds and removes only uniquely named temporary fixture rules.
"""
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
CLI = Path(os.environ.get("AIPROMPTBRIDGE_TEST_CLI", str(ROOT / "aipromptbridge")))


def request(*args):
    process = subprocess.run([str(CLI), *args], text=True, capture_output=True, timeout=35)
    result = json.loads(process.stdout)
    if process.returncode:
        raise RuntimeError(json.dumps(result))
    return result


def wait_for(condition, description, timeout=25):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = condition()
        if result:
            return result
        time.sleep(0.4)
    raise AssertionError(description)


def main():
    setup = request("status")
    if not setup["acknowledgment"]["accepted"] or not setup["accessibility"] or not setup["allowed_operations"]["buttons"]:
        print("SKIP: Native auto-allow verification needs acknowledged app access, Accessibility, and prompt buttons.")
        return 77
    original = request("auto-allow", "status")["auto_allow"]
    fixture_name = "AIPromptBridge Auto-Allow " + uuid.uuid4().hex[:8]
    with tempfile.TemporaryDirectory(prefix="aipromptbridge-auto-allow-live-") as folder:
        root = Path(folder)
        binary_source = root / "Fixture"
        subprocess.run(["xcrun", "swiftc", str(ROOT / "tests/AutoAllowFixture.swift"), "-o", str(binary_source), "-framework", "AppKit"], check=True)
        processes = []
        try:
            request("auto-allow", "enable", "--app-name", fixture_name)
            for variant in ("original", "replacement", "negative", "password", "unselected", "disabled"):
                # Different app paths, executable files, and bundle IDs share one displayed name.
                display_name = fixture_name + " Other" if variant == "unselected" else fixture_name
                app = root / variant / (display_name + ".app")
                binary = app / "Contents/MacOS/Fixture"
                binary.parent.mkdir(parents=True)
                binary.write_bytes(binary_source.read_bytes()); binary.chmod(0o755)
                with (app / "Contents/Info.plist").open("wb") as file:
                    plistlib.dump({"CFBundleIdentifier": "io.github.bj97301.aipromptbridge.test." + variant,
                                  "CFBundleName": display_name, "CFBundleDisplayName": display_name,
                                  "CFBundleExecutable": "Fixture", "CFBundlePackageType": "APPL"}, file)
                subprocess.run(["codesign", "--force", "--sign", "-", str(app)], check=True, capture_output=True)
                if variant == "disabled":
                    request("auto-allow", "disable")
                result_path = root / (variant + ".result")
                args = [str(binary), "--result", str(result_path)]
                if variant in ("negative", "password"):
                    args.append("--" + variant)
                process = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                processes.append(process)
                event = wait_for(lambda: next((e for e in request("auto-allow", "history")["alerts"]
                                              if e["app_name"] == display_name and (e.get("title") == "AIPromptBridge auto-allow test"
                                                  or "AIPromptBridge auto-allow test" in " ".join(e.get("text", [])))
                                              and e["id"] not in known_events), None), "Fixture alert did not reach history")
                known_events.add(event["id"])
                if variant in ("original", "replacement"):
                    wait_for(result_path.exists, "Selected name's Allow button was not pressed")
                    assert result_path.read_text() == "allowed"
                    process.wait(timeout=10)
                    wait_for(lambda: any(e["id"] == event["id"] and e["status"] == "delivered"
                                         for e in request("auto-allow", "history")["alerts"]), "Delivery result missing from history")
                else:
                    time.sleep(3)
                    assert process.poll() is None and not result_path.exists(), variant + " was unexpectedly auto-approved"
                    dialog = next(d for d in request("scan", "--pid", str(process.pid))["dialogs"]
                                  if d["title"] == "AIPromptBridge auto-allow test" or "Harmless fixture." in " ".join(d["text"]))
                    request("press", dialog["id"], "--button", "Cancel")
                    process.wait(timeout=10)
                    assert result_path.read_text() == "cancelled"
                print("PASS: native alert " + variant)
        finally:
            for process in processes:
                if process.poll() is None:
                    process.terminate(); process.wait(timeout=5)
            request("auto-allow", "remove", "--app-name", fixture_name)
            if original.get("app_rules_enabled", original["enabled"]):
                request("auto-allow", "enable")
            else:
                request("auto-allow", "disable")
            if "external_drives_enabled" in original:
                request("auto-allow", "external-drives", "enable" if original["external_drives_enabled"] else "disable")
    return 0


known_events = set()
if __name__ == "__main__":
    sys.exit(main())
