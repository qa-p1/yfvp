#!/usr/bin/env python3
"""Starts a built yfvp and lets it play a small video: the window opens, the picture has its size, and the time moves.

    tool/smoke.py <the app> [--picture shot.png] [--window] [--seconds 90] [--times 3]

With --window it also fills the whole screen, becomes the small window that stays above the others, and comes back.
It has a library of its own in a folder of its own, never goes out to the internet (but for --video), and ends the yfvp it started.
"""

import argparse
import glob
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
        shot = subprocess.Popen(command, env=dict(os.environ, YFVP_PICTURE=os.path.abspath(path)), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            shot.wait(60)
        except subprocess.TimeoutExpired:  # a Mac may wait for ever for somebody to allow it; the pictures are only for people
            shot.kill()
            shutil.which = lambda _: None
            print("No pictures here:", command[0], "does not answer.", flush=True)


LIMIT = 3_000_000  # kB of memory. More is a leak, and would take the whole machine down with it.
_told = [0.0]


def use(pid):
    """What yfvp takes of this Mac or Linux machine, said every five seconds. More than the limit is an answer too."""
    if sys.platform == "win32" or time.monotonic() - _told[0] < 1:
        return None
    try:
        memory, share = subprocess.run(["ps", "-o", "rss=,%cpu=", "-p", str(pid)], capture_output=True, text=True, timeout=10).stdout.split()
    except (ValueError, subprocess.TimeoutExpired):
        return None
    if time.monotonic() - _told[0] >= 5:
        _told[0] = time.monotonic()
        print(f"  {time.strftime('%H:%M:%S')} {int(memory) // 1000} MB, {share} % of a processor", flush=True)
    return f"yfvp took {int(memory) // 1000} MB of memory" if int(memory) > LIMIT else None


def stuck(pid):
    """It should have been done by now. What is a Mac's main thread waiting for?"""
    try:
        said = subprocess.run(["sample", str(pid), "2", "-mayDie"], capture_output=True, text=True, timeout=40).stdout
    except subprocess.TimeoutExpired:
        print("  nobody can look inside either", flush=True)
        return
    at = said.find("Call graph:")
    print("What it was doing after a while:", said[at : at + 9000] if at >= 0 else said[-1500:], sep="\n", flush=True)


def crash(pid):
    """What the system wrote about a crash of this one: the reason, and where it was."""
    for f in glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/yfvp*.ips")):
        with open(f, encoding="utf-8", errors="replace") as o:
            try:
                r = json.loads(o.read().split("\n", 1)[1])
            except (IndexError, ValueError):
                continue
        if r.get("pid") != pid:
            continue
        images = r.get("usedImages", [])
        frames = r.get("threads", [{}])[r.get("faultingThread", 0)].get("frames", [])[:25]
        where = [f"{images[x['imageIndex']].get('name', '?')} {x.get('symbol', x.get('imageOffset'))}" for x in frames]
        return "\n".join([str(r.get("exception")), str(r.get("termination")), str(r.get("asi")), *where])
    return "no report of a crash"


def main():
    a = argparse.ArgumentParser()
    a.add_argument("app")
    a.add_argument("--picture")
    a.add_argument("--window", action="store_true", help="the first time, also try the whole screen and the small window")
    a.add_argument("--seconds", type=int, default=90)
    a.add_argument("--video", help="the id of a real video on YouTube, in place of the small file; not every machine is let in there")
    a.add_argument("--times", type=int, default=3, help="a video that starts only most of the time shows up this way")
    a = a.parse_args()
    for _ in range(a.times):
        once(a)
        a.window = False


def look(r):
    """What is wrong with the window, or None."""
    w, full, small = (r[k] for k in ("window", "full", "small"))
    if w["width"] > full["width"] or w["height"] > full["height"]:
        return "the window is larger than the screen"
    if not full["full"] or full["width"] * full["height"] <= w["width"] * w["height"]:
        return "it did not fill the whole screen"
    for x in (small, r["second small"]):
        if x["full"] or not x["top"] or x["width"] > 700 or abs(x["width"] / x["height"] - 16 / 9) > 0.1:
            return "it did not become a small window above the others"
    if r["smallAt"] == r["smallAtLater"]:
        return "the small window stood still"
    for when in ("again", "after full", "after a quick look", "after small", "after many sizes"):
        x = r[when]
        if x["full"] or x["top"] or any(abs(x[k] - w[k]) > 12 for k in ("x", "y", "width", "height")):
            return f"it did not come back as it was ({when})"
    return None


def once(a):
    folder = tempfile.mkdtemp(prefix="yfvp-smoke-")
    out = os.path.join(folder, "result.json")
    log = os.path.join(folder, "log.txt")
    env = dict(os.environ, YFVP_DIR=os.path.join(folder, "data"), YFVP_SMOKE=a.video or os.path.join(HERE, "smoke.mp4"), YFVP_SMOKE_OUT=out)
    env["YFVP_AUDIO_OUT"] = "null"  # machines that build have no loudspeaker
    env["YFVP_MPV_LOG"] = mpv = os.path.join(folder, "mpv.txt")
    if a.window:
        env["YFVP_SMOKE_WINDOW"] = "1"
    why = r = None
    with open(log, "wb") as to:
        # Last in the queue for the processor: a machine without a graphics card must still answer while yfvp draws.
        polite = [] if sys.platform == "win32" else ["nice", "-n", "15"]
        running = subprocess.Popen([*polite, os.path.abspath(a.app)], env=env, stdout=to, stderr=subprocess.STDOUT)
        try:
            end = time.monotonic() + a.seconds
            inside = time.monotonic() + min(45, a.seconds / 2) if sys.platform == "darwin" and shutil.which("sample") else None
            while not os.path.exists(out):
                if running.poll() is not None:
                    why = f"yfvp ended by itself with {running.returncode}"
                    break
                if time.monotonic() > end:
                    why = f"nothing played within {a.seconds} seconds"
                    break
                if inside and time.monotonic() > inside:
                    inside = None
                    began = time.monotonic()
                    stuck(running.pid)
                    end += time.monotonic() - began  # yfvp waits for us meanwhile
                why = use(running.pid)
                if why:
                    break
                for step in ("window", "full", "small", "again", "sizes"):
                    if os.path.exists(f"{out}.{step}"):
                        print("  " + step, flush=True)
                        time.sleep(0.6)
                        own = f"{out}.{step}.png"
                        if a.picture and os.path.exists(own):
                            shutil.copy(own, a.picture.replace(".png", f"-{step}.png"))
                        elif a.picture:
                            picture(a.picture.replace(".png", f"-{step}.png"))
                        os.remove(f"{out}.{step}")
                time.sleep(0.2)
            if a.picture and sys.platform != "darwin":  # a Mac asks somebody first, so yfvp draws its own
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
        if r["failure"] or r["at"] < 2 or not a.video and (r["width"] != 640 or r["height"] != 360):
            why = "the video did not play"
        elif not r["keys"]:
            why = "the media keys did not start"
        elif a.window:
            why = look(r)
    if why:
        with open(log, encoding="utf-8", errors="replace") as f:
            print(f.read()[-6000:])
        if os.path.exists(mpv):
            with open(mpv, encoding="utf-8", errors="replace") as f:
                print("What the player wrote:", f.read()[-9000:], sep="\n")
        print("FAILED:", why)
        if sys.platform == "darwin" and "GITHUB_ACTIONS" in os.environ:
            # The Intel machines there sometimes die before their log is kept. A note is sent at once.
            time.sleep(4)  # the system writes its report about a crash a moment later
            note = f"{why}\n{r}\n{crash(running.pid)}"
            print("::error title=smoke::" + note[:3900].replace("%", "%25").replace("\r", "").replace("\n", "%0A"), flush=True)
        sys.exit(1)
    shutil.rmtree(folder, ignore_errors=True)
    print("It plays.")


main()
