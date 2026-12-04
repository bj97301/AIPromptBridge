#!/usr/bin/env python3
"""Deadline and cancellation checks need no Accessibility permission or real UI."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="aipromptbridge-ax-execution-") as temporary:
    binary = Path(temporary) / "ax-execution-tests"
    names = ["AXExecution.swift", "Accessibility.swift", "AutoAllow.swift", "Support.swift", "OperationPolicy.swift"]
    subprocess.run(["xcrun", "swiftc", "-swift-version", "5", *[str(ROOT / "Sources" / name) for name in names],
                    str(ROOT / "tests/AXExecutionTests.swift"), "-o", str(binary),
                    "-framework", "AppKit", "-framework", "ApplicationServices"], check=True)
    subprocess.run([str(binary)], check=True)
