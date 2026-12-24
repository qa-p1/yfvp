#!/usr/bin/env python3
"""Starts a built yfvp and lets it play a small video: the window opens, the picture has its size, and the time moves.

    tool/smoke.py <the app> [--picture shot.png] [--seconds 90] [--times 3]

It has a library of its own in a folder of its own, never goes out to the internet, and ends the yfvp it started.
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def picture(path):
    if sys.platform == "win32":
        script = (
            "Add-Type -AssemblyName System.Windows.Forms,System.Drawing;"
            "$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds;"
            "$i=New-Object System.Drawing.Bitmap $b.Width,$b.Height;"
            "[System.Drawing.Graphics]::FromImage($i).CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);"
            "$i.Save($env:YFVP_PICTURE)"
        )
        command = ["powershell", "-NoProfile", "-Command", script]
    elif sys.platform == "darwin":
        command = ["screencapture", "-x", path]
    else:
        command = ["import", "-window", "root", path]
    if shutil.which(command[0]):
        subprocess.run(command, env=dict(os.environ, YFVP_PICTURE=os.path.abspath(path)), capture_output=True, timeout=60)


def main():
    a = argparse.ArgumentParser()
    a.add_argument("app")
    a.add_argument("--picture")
    a.add_argument("--seconds", type=int, default=90)
    a.add_argument("--times", type=int, default=3, help="a video that starts only most of the time shows up this way")
    a = a.parse_args()
    for _ in range(a.times):
        once(a)


def once(a):
    folder = tempfile.mkdtemp(prefix="yfvp-smoke-")
    out = os.path.join(folder, "result.json")
    log = os.path.join(folder, "log.txt")
    env = dict(os.environ, YFVP_DIR=os.path.join(folder, "data"), YFVP_SMOKE=os.path.join(HERE, "smoke.mp4"), YFVP_SMOKE_OUT=out)
    env["YFVP_AUDIO_OUT"] = "null"  # machines that build have no loudspeaker
    why = None
    with open(log, "wb") as to:
        running = subprocess.Popen([os.path.abspath(a.app)], env=env, stdout=to, stderr=subprocess.STDOUT)
        try:
            end = time.monotonic() + a.seconds
            while not os.path.exists(out):
                if running.poll() is not None:
                    why = f"yfvp ended by itself with {running.returncode}"
                    break
                if time.monotonic() > end:
                    why = f"nothing played within {a.seconds} seconds"
                    break
                time.sleep(0.2)
            if a.picture:
                picture(a.picture)
        finally:
            if running.poll() is None:
                running.terminate()
                try:
                    running.wait(10)
                except subprocess.TimeoutExpired:
                    running.kill()
    if not why:
        with open(out, encoding="utf-8") as f:
            r = json.load(f)
        print(r)
        if r["failure"] or r["at"] < 2 or r["width"] != 640 or r["height"] != 360:
            why = "the video did not play"
    if why:
        with open(log, encoding="utf-8", errors="replace") as f:
            print(f.read()[-6000:])
        print("FAILED:", why)
        sys.exit(1)
    shutil.rmtree(folder, ignore_errors=True)
    print("It plays.")


main()
