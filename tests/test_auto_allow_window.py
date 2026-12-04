#!/usr/bin/env python3
"""Exercise the actual AppKit picker and alert history without Accessibility or real preferences."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="aipromptbridge-auto-allow-window-") as directory:
    binary = Path(directory) / "window-tests"
    subprocess.run(["xcrun", "swiftc", "-swift-version", "5", str(ROOT / "Sources/AutoAllow.swift"),
                    str(ROOT / "Sources/AutoAllowWindow.swift"), str(ROOT / "Sources/Help.swift"),
                    str(ROOT / "tests/AutoAllowWindowTests.swift"), "-o", str(binary), "-framework", "AppKit"], check=True)
    subprocess.run([str(binary)], check=True)
