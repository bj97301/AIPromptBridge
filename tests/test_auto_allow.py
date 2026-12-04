#!/usr/bin/env python3
"""Exercise auto-allow decisions, scheduling, and CLI dispatch without touching this Mac's settings."""
from contextlib import redirect_stdout
import importlib.machinery
import importlib.util
import io
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="aipromptbridge-auto-allow-") as temporary:
    binary = Path(temporary) / "auto-allow-tests"
    subprocess.run(["xcrun", "swiftc", "-swift-version", "5", str(ROOT / "Sources/AutoAllow.swift"),
                    str(ROOT / "Sources/OperationPolicy.swift"), str(ROOT / "tests/AutoAllowTests.swift"), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)

loader = importlib.machinery.SourceFileLoader("auto_allow_cli", str(ROOT / "cli/aipromptbridge"))
spec = importlib.util.spec_from_loader(loader.name, loader)
cli = importlib.util.module_from_spec(spec)
loader.exec_module(cli)
setup = {"status": "ok", "acknowledgment": {"accepted": True}, "allowed_operations": {"buttons": True}}
for args, expected in [
    (["enable", "--app-name", "Virtual Rideout", "--app-name", "Another App"], {"op": "auto-allow.enable", "app_names": ["Virtual Rideout", "Another App"]}),
    (["enable"], {"op": "auto-allow.enable", "app_names": []}),
    (["remove", "--app-name", "Virtual Rideout"], {"op": "auto-allow.remove", "app_names": ["Virtual Rideout"]}),
    (["disable"], {"op": "auto-allow.disable"}),
    (["status"], {"op": "auto-allow.status"}),
    (["history"], {"op": "auto-allow.history"}),
    (["open"], {"op": "auto-allow.open"}),
    (["external-drives", "enable"], {"op": "auto-allow.external-drives", "enabled": True}),
    (["external-drives", "disable"], {"op": "auto-allow.external-drives", "enabled": False}),
]:
    calls = []
    def request(payload):
        calls.append(payload)
        return setup if payload["op"] == "status" else {"status": "ok"}
    with patch.object(sys, "argv", ["bridge", "auto-allow", *args]), patch.object(cli, "request", request), redirect_stdout(io.StringIO()):
        assert cli.main() == 0
    assert calls[-1] == expected, calls

for setup in [
    {"status": "ok", "acknowledgment": {"accepted": False}},
    {"status": "ok", "acknowledgment": {"accepted": True}, "allowed_operations": {"buttons": False}},
]:
    with patch.object(sys, "argv", ["bridge", "auto-allow", "enable", "--app-name", "Virtual Rideout"]), patch.object(cli, "request", return_value=setup) as request, redirect_stdout(io.StringIO()):
        assert cli.main() == 1
        assert request.call_count == 1
    with patch.object(sys, "argv", ["bridge", "auto-allow", "disable"]), patch.object(cli, "request", return_value={"status": "ok"}) as request, redirect_stdout(io.StringIO()):
        assert cli.main() == 0
        assert request.call_args.args[0] == {"op": "auto-allow.disable"}
    with patch.object(sys, "argv", ["bridge", "auto-allow", "external-drives", "enable"]), patch.object(cli, "request", return_value=setup) as request, redirect_stdout(io.StringIO()):
        assert cli.main() == 1
        assert request.call_count == 1
    with patch.object(sys, "argv", ["bridge", "auto-allow", "external-drives", "disable"]), patch.object(cli, "request", return_value={"status": "ok"}) as request, redirect_stdout(io.StringIO()):
        assert cli.main() == 0
        assert request.call_args.args[0] == {"op": "auto-allow.external-drives", "enabled": False}
print("PASS: CLI enable, remove, status, history, open, blocked enable, and unconditional disable")
