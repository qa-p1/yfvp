#!/usr/bin/env python3
"""yfvp's player on an iPhone of the simulator: is it as fast as the finger wants, and does it go on after another app had the sound?

    tool/phone/hold.py <Runner.app>
"""

import json
import math
import os
import plistlib
import struct
import subprocess
import sys
import tempfile
import time
import wave

APP, OTHER = "io.github.qap1.yfvp", "io.github.qap1.reel"
HERE = os.path.dirname(os.path.abspath(__file__))


def sh(*a, **k):
    r = subprocess.run(a, capture_output=True, text=True, **k)
    if r.returncode:
        sys.exit(f"{' '.join(a)}\n{r.stdout}{r.stderr}")
    return r.stdout.strip()


def reel():
    d = os.path.join(tempfile.mkdtemp(), "Reel.app")
    os.mkdir(d)
    sdk = sh("xcrun", "-sdk", "iphonesimulator", "--show-sdk-path")
    sh("xcrun", "-sdk", "iphonesimulator", "swiftc", "-parse-as-library", "-sdk", sdk, "-target", f"{os.uname().machine}-apple-ios16.0-simulator", f"{HERE}/reel.swift", "-o", f"{d}/Reel")
    with open(f"{d}/Info.plist", "wb") as f:
        plistlib.dump({"CFBundleIdentifier": OTHER, "CFBundleExecutable": "Reel", "CFBundleName": "Reel", "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "CFBundleShortVersionString": "1", "MinimumOSVersion": "16.0", "UILaunchScreen": {}}, f)
    with wave.open(f"{d}/reel.wav", "wb") as w:
        w.setparams((1, 2, 22050, 0, "NONE", ""))
        w.writeframes(b"".join(struct.pack("<h", int(3000 * math.sin(i * 880 * 2 * math.pi / 22050))) for i in range(22050)))
    return d


phones = json.loads(sh("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"]
phone = [d["udid"] for v in phones.values() for d in v if "iPhone" in d["name"]][-1]
subprocess.run(["xcrun", "simctl", "boot", phone], check=False)
sh("xcrun", "simctl", "bootstatus", phone, "-b")
sim = lambda what, *a: sh("xcrun", "simctl", what, phone, *a)
server = subprocess.Popen([sys.executable, f"{HERE}/../speed/serve.py", "8765"], stderr=subprocess.DEVNULL)
bad = []
try:
    sim("install", sys.argv[1])
    sim("install", reel())
    sim("launch", APP)
    log = os.path.join(sim("get_app_container", APP, "data"), "tmp", "hold.txt")

    def lines():
        with open(log, encoding="utf-8") as f:
            return [json.loads(x) for x in f if x.endswith("\n")]

    end = time.monotonic() + 330
    while not (os.path.exists(log) and lines() and lines()[-1]["part"] == "sound"):
        if time.monotonic() > end:
            sys.exit(f"It never got through: {os.path.exists(log) and lines()[-2:]}")
        time.sleep(1)

    parts = []
    for x in lines():
        if not parts or parts[-1][0] != x["part"]:
            parts.append((x["part"], []))
        parts[-1][1].append(x)
    # The last part of every speed, when it has had its time to get there.
    for i, (name, x) in enumerate(parts):
        late = x[len(x) // 2 :]
        long = (late[-1]["t"] - late[0]["t"]) / 1000 or 1
        went, stood = (late[-1]["at"] - late[0]["at"]) / long, sum(a["waiting"] for a in x) / len(x)
        back = min([b["at"] - a["at"] for a, b in zip(x, x[1:])] or [0])
        # The first one still loads, one is over at once, and the one without files goes no faster than twice.
        want = float(name) if name[0].isdigit() and i > 1 and long > 0.5 else None
        want = want and min(want, x[-1]["fastest"])
        ok = not want or abs(went - want) < 0.2 * want and not late[-1]["waiting"]
        if name == "cut":  # Quiet at first, and then it goes on although nobody says that it may.
            early = [a for a in x if a["t"] - x[0]["t"] < 1500]
            ok = early[-1]["at"] - early[3]["at"] < 0.2 and went > 0.7
        if name == "paused":
            ok = x[-1]["at"] - x[5]["at"] < 0.1
        print(f"{'OK  ' if ok else 'BAD '} {i:2} asked {name}: went {went:.2f}, waiting {stood:.0%} of the time, largest step back {back:.2f} s, at most {x[-1]['fastest']}, {x[-1]['error']}")
        if not ok:
            bad.append(f"{i} asked {name}: went {went:.2f}")

    def goes(seconds=2.5):
        a = lines()[-1]
        time.sleep(seconds)
        b = lines()[-1]
        return b["at"] != a["at"], b

    for name, polite, seconds in (("a reel whose app is closed", None, 7), ("a reel that ends", 7, 9)):
        sim("launch", OTHER, *(["--polite", str(polite)] if polite else []))
        time.sleep(3)
        on, now = goes()
        print(f"     during it: {'plays, because the simulator lets both' if on else 'quiet'}, {now}")
        time.sleep(seconds - 5.5)
        if not polite:
            sim("terminate", OTHER)
        began, back = time.monotonic(), False
        while time.monotonic() - began < 15 and not back:
            back, now = goes(1.5)
        print(f"{'OK  ' if back else 'BAD '} {name}: {'goes on' if back else 'did not come back'}, {now}")
        if not back:
            bad.append(name)
        subprocess.run(["xcrun", "simctl", "terminate", phone, OTHER], check=False, capture_output=True)
finally:
    server.kill()
if bad:
    sys.exit("BAD: " + "; ".join(bad))
