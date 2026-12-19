#!/usr/bin/env python3
"""Runs the Snap Camera Kit on-device test on an Android phone (or emulator).

Grants the camera permission through the REAL system dialog (uiautomator), runs
integration_test/camera_kit_device_test.dart, then checks with adb that the saved photo exists and
optionally pulls the newest screenshot of the screen so a human can look at the Lens.

Usage (from mobile/):  python3 test/integration/run_camera_kit_on_device.py [device-id] [--screenshots DIR]

Needs JDK 17 for the Gradle build:  JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-17.jdk/Contents/Home
Prints DEVICE_REPORT lines only; the Snap token is never printed. A pass means the pipeline ran, NOT that
the Lens looks right: look at the screenshots / the saved photo. Emulator results are not physical-device results.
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
PKG = "com.newlooks.hairbeard"
args = [a for a in sys.argv[1:]]
shots = None
if "--screenshots" in args:
    i = args.index("--screenshots")
    shots = Path(args[i + 1])
    shots.mkdir(parents=True, exist_ok=True)
    del args[i:i + 2]
device = args[0] if args else "emulator-5554"


def adb(*a, **kw):
    return subprocess.run([ADB, "-s", device, *a], capture_output=True, text=True, timeout=60, **kw)


def tap_button(labels):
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


stop = threading.Event()


def tapper():
    while not stop.is_set():
        if tap_button({"while using the app", "allow", "only this time"}):
            print("[driver] granted the camera permission", flush=True)
            time.sleep(3)
        time.sleep(1.5)


def screenshotter():
    n = 0
    while not stop.is_set():
        time.sleep(4)
        if shots is None:
            continue
        png = subprocess.run([ADB, "-s", device, "exec-out", "screencap", "-p"], capture_output=True, timeout=30).stdout
        if png:
            n += 1
            (shots / f"screen_{n:03d}.png").write_bytes(png)


adb("uninstall", PKG)  # fresh install => permission starts ungranted
threading.Thread(target=tapper, daemon=True).start()
threading.Thread(target=screenshotter, daemon=True).start()
try:
    proc = subprocess.run(
        ["flutter", "test", "integration_test/camera_kit_device_test.dart", "-d", device, "-r", "expanded"],
        capture_output=True, text=True,
    )
finally:
    stop.set()
out = proc.stdout + proc.stderr
log = os.environ.get("DRIVER_LOG")
if log:
    Path(log).write_text(out)
for line in out.splitlines():
    if any(k in line for k in ("DEVICE_REPORT", "All tests passed", "Some tests failed", "Timed out", "Expected", "Camera Kit", "[ERROR]")):
        print(line.strip())
saved = adb("shell", "ls -t '/storage/emulated/0/Pictures/New Looks'").stdout.split()
print(f"newest saved photos on device (Pictures/New Looks): {saved[:3]}")
if saved and shots is not None:
    pulled = shots / "saved_photo.jpg"
    adb("pull", f"/storage/emulated/0/Pictures/New Looks/{saved[0]}", str(pulled))
    print(f"pulled the newest photo to {pulled}")
print(f"exit code: {proc.returncode}")
sys.exit(proc.returncode)
