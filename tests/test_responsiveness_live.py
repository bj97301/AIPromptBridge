#!/usr/bin/env python3
"""Verify real approvals and socket responsiveness around stalled AX children.
Only disposable background fixtures are stopped. No host memory exhaustion,
permission reset, foreground activation, or real credentials are used.
"""
import concurrent.futures
import json
import os
from pathlib import Path
import plistlib
import signal
import socket
import subprocess
import tempfile
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "aipromptbridge"


def request(op, **kwargs):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
        connection.settimeout(12)
        connection.connect(f"/tmp/io.github.bj97301.aipromptbridge-{os.getuid()}/control.sock")
        connection.sendall(json.dumps({"op": op, "deadline": time.time() + 10, **kwargs}).encode() + b"\n")
        data = b""
        while b"\n" not in data:
            part = connection.recv(65536)
            if not part:
                raise AssertionError("Bridge closed the socket without a response")
            data += part
        return json.loads(data)


def configure(*args):
    subprocess.run([str(CLI), "auto-allow", *args], check=True, capture_output=True, text=True, timeout=15)


def main():
    setup = request("status")
    if not (setup["accessibility"] and setup["acknowledgment"]["accepted"] and setup["allowed_operations"]["buttons"]):
        print("SKIP: This test needs the installed app's existing acknowledgment, Accessibility, and button access.")
        return 77
    original = setup["auto_allow"]
    token = uuid.uuid4().hex[:8]
    slow_name = "AX Slow " + token
    fast_name = "AX Fast " + token
    processes = []
    latencies = []
    with tempfile.TemporaryDirectory(prefix="aipromptbridge-responsive-") as temporary:
        folder = Path(temporary)

        def fixture(name, source, suffix):
            app = folder / suffix / (name + ".app")
            binary = app / "Contents/MacOS/Fixture"
            binary.parent.mkdir(parents=True)
            subprocess.run(["xcrun", "swiftc", str(ROOT / "tests" / source), "-o", str(binary),
                            "-framework", "AppKit"], check=True)
            with (app / "Contents/Info.plist").open("wb") as stream:
                plistlib.dump({"CFBundleIdentifier": "io.github.bj97301.aipromptbridge.responsiveness." + token + suffix,
                              "CFBundleName": name, "CFBundleExecutable": "Fixture", "CFBundlePackageType": "APPL",
                              "LSUIElement": True}, stream)
            subprocess.run(["codesign", "--force", "--sign", "-", str(app)], check=True, capture_output=True)
            return binary

        slow_binary = fixture(slow_name, "SlowAXFixture.swift", "slow")
        fast_binary = fixture(fast_name, "AutoAllowFixture.swift", "fast")
        try:
            configure("enable", "--app-name", slow_name, "--app-name", fast_name)
            slow = subprocess.Popen([str(slow_binary)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            processes.append(slow)
            time.sleep(0.5)
            start = time.monotonic()
            scan = request("scan", pid=slow.pid)
            elapsed = time.monotonic() - start
            assert elapsed < 2, ("A stalled child exceeded the bounded scan budget", elapsed)
            assert not scan["dialogs"], "A partial AX tree must never create an actionable ticket"
            assert any(c["status"] in {"partial", "unavailable", "cooldown"} for c in scan["coverage"]), scan
            print(f"PASS: stalled child returns partial coverage in {elapsed:.3f}s; no actionable ticket")

            # Block the entire target as well, then ask for a manual desktop scan
            # while another client checks status. The two AX lanes remain separate.
            os.kill(slow.pid, signal.SIGSTOP)
            with concurrent.futures.ThreadPoolExecutor() as pool:
                pending = pool.submit(request, "scan")
                time.sleep(0.05)
                for _ in range(5):
                    start = time.monotonic(); state = request("status"); duration = time.monotonic() - start
                    assert state["status"] == "ok" and duration < 1, (duration, state)
                    latencies.append(duration)
                scan = pending.result(timeout=12)
                assert scan["status"] == "ok"
            print(f"PASS: status remains responsive during a desktop scan; max {max(latencies):.3f}s")

            for index in range(3):
                output = folder / f"fast-{index}.result"
                started = time.monotonic()
                process = subprocess.Popen([str(fast_binary), "--result", str(output)],
                                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                processes.append(process)
                while time.monotonic() - started < 8 and not output.exists():
                    time.sleep(0.1)
                assert output.exists() and output.read_text() == "allowed", "A stopped unrelated app starved a live Allow dialog"
                process.wait(timeout=5)
                print(f"PASS: background Allow fixture {index + 1} approved in {time.monotonic() - started:.3f}s beside stopped app")
            return 0
        finally:
            for process in processes:
                if process.poll() is None:
                    os.kill(process.pid, signal.SIGCONT)
                    process.terminate()
                    process.wait(timeout=8)
            configure("remove", "--app-name", slow_name, "--app-name", fast_name)
            if not original["app_rules_enabled"]:
                configure("disable")
            configure("external-drives", "enable" if original["external_drives_enabled"] else "disable")


if __name__ == "__main__":
    raise SystemExit(main())
