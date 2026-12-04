#!/usr/bin/env python3
"""Request real removable-drive access from a disposable app, without reading file contents.
Pass an existing external volume mount path. Does not reset any macOS permissions.
"""
import argparse
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
CLI = Path(os.environ.get("AIPROMPTBRIDGE_TEST_CLI", str(ROOT / "aipromptbridge")))


def request(*args):
    return json.loads(subprocess.check_output([str(CLI), *args], text=True, timeout=35))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("volume", type=Path)
    args = parser.parse_args()
    volume = args.volume.absolute()
    if volume.parent != Path("/Volumes") or not volume.is_dir():
        raise SystemExit("Select an existing external volume directly under /Volumes.")
    setup = request("status")
    if not setup.get("auto_allow", {}).get("external_drives_active"):
        print("SKIP: Global external-drive approvals need app access, Accessibility, allowed buttons, and the enabled rule.")
        return 77
    token = uuid.uuid4().hex
    name = "AIPromptBridge Drive Access " + token[:8]
    with tempfile.TemporaryDirectory(prefix="aipromptbridge-drive-test-") as folder:
        root = Path(folder)
        app = root / (name + ".app")
        binary = app / "Contents/MacOS/DriveFixture"
        binary.parent.mkdir(parents=True)
        subprocess.run(["xcrun", "swiftc", str(ROOT / "tests/ExternalDriveFixture.swift"), "-o", str(binary), "-framework", "AppKit"], check=True)
        with (app / "Contents/Info.plist").open("wb") as file:
            plistlib.dump({"CFBundleIdentifier": "io.github.bj97301.aipromptbridge.drive-test." + token,
                          "CFBundleName": name, "CFBundleDisplayName": name,
                          "CFBundleExecutable": "DriveFixture", "CFBundlePackageType": "APPL"}, file)
        subprocess.run(["codesign", "--force", "--sign", "-", str(app)], check=True, capture_output=True)
        output = root / "result.json"
        subprocess.run(["open", "-g", "-n", str(app), "--args", "--volume", str(volume), "--result", str(output)], check=True)
        try:
            deadline = time.monotonic() + 45
            while time.monotonic() < deadline and not output.exists():
                time.sleep(.5)
            if not output.exists():
                raise AssertionError("The drive request is still waiting; inspect its live system alert.")
            result = json.loads(output.read_text())
            assert result["status"] == "ok", result
            # Allow AXPress's delayed closure observation to finish.
            time.sleep(1)
            history = request("auto-allow", "history")["alerts"]
            # macOS may include the bundle's .app suffix in the consent requester.
            approved = [e for e in history if e.get("app_name") in {name, app.name} and e.get("status") == "delivered"
                        and e.get("rule") == "external_drive_access"]
            if not approved:
                print("INCONCLUSIVE: The drive root was accessible without a recorded permission prompt; this does not prove real system auto-approval.")
                return 77
            print("PASS: real macOS removable-volume prompt auto-approved for an unlisted app; root listing succeeded; file contents were not read")
            return 0
        finally:
            # Stop only the disposable app if a permission sheet is still open.
            for process in request("apps").get("apps", []):
                if process.get("bundle_id") == "io.github.bj97301.aipromptbridge.drive-test." + token:
                    try:
                        os.kill(process["pid"], 15)
                    except ProcessLookupError:
                        pass


if __name__ == "__main__":
    raise SystemExit(main())
