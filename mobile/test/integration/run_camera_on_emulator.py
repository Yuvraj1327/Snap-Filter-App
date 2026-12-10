#!/usr/bin/env python3
"""Runs the on-device camera tests on an Android emulator/device.

Handles the REAL system permission dialog by tapping its buttons via uiautomator,
first denying (permission screen test), then granting (full camera test).
Usage (from mobile/): python3 test/integration/run_camera_on_emulator.py [device-id]
Set DRIVER_LOG=/path/prefix.log to keep the full flutter output per test file.
Emulator results are NOT physical-device results; see the report.
"""
import os
import re
import subprocess
import sys
import threading
import time
import xml.etree.ElementTree as ET
from pathlib import Path

ADB = str(Path.home() / "Library/Android/sdk/platform-tools/adb")
PKG = "com.example.snap_filter_app"
device = sys.argv[1] if len(sys.argv) > 1 else "emulator-5554"


def adb(*args, **kw):
    return subprocess.run([ADB, "-s", device, *args], capture_output=True, text=True, timeout=60, **kw)


def tap_button(labels):
    """Tap the first on-screen node whose text matches one of labels (case-insensitive)."""
    adb("shell", "uiautomator", "dump", "/sdcard/ui.xml")
    xml = adb("exec-out", "cat", "/sdcard/ui.xml").stdout
    try:
        root = ET.fromstring(xml)
    except ET.ParseError:
        return False
    for node in root.iter("node"):
        text = (node.get("text") or "").strip().lower()
        if text in labels and node.get("clickable") == "true":
            x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
            adb("shell", "input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))
            return True
    return False


def run(test_file, labels):
    stop = threading.Event()

    def tapper():
        while not stop.is_set():
            if tap_button(labels):
                print(f"[driver] tapped one of {sorted(labels)}", flush=True)
                time.sleep(3)
            time.sleep(1.5)

    adb("uninstall", PKG)  # fresh install => permission starts ungranted
    threading.Thread(target=tapper, daemon=True).start()
    try:
        proc = subprocess.run(
            ["flutter", "test", test_file, "-d", device, "-r", "expanded"],
            capture_output=True, text=True,
        )
    finally:
        stop.set()
    out = proc.stdout + proc.stderr
    log = os.environ.get("DRIVER_LOG")  # optional: keep the full flutter output for diagnosis
    if log:
        Path(log).with_suffix(f".{Path(test_file).stem}.log").write_text(out)
    for line in out.splitlines():
        if "DEVICE_REPORT" in line or "All tests passed" in line or "Some tests failed" in line or "Timed out" in line or "Expected" in line:
            print(line.strip())
    return proc.returncode


rc1 = run("integration_test/camera_permission_test.dart", {"don't allow", "don’t allow", "deny"})
rc2 = run("integration_test/camera_device_test.dart", {"while using the app", "allow"})
print(f"exit codes: denied-path={rc1} camera-path={rc2}")
sys.exit(rc1 or rc2)
