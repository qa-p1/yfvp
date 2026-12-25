#!/usr/bin/env python3
"""Serves a picture and a sound the way YouTube has them, two mp4 files in pieces, and as the list that yfvp makes of them.

    serve.py <port>
"""

import os
import re
import struct
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = sys.argv[2]


def make():
    pieces = ["-f", "mp4", "-movflags", "+dash+delay_moov+global_sidx+default_base_moof", "-frag_duration", "5000000"]
    run = ["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i"]
    picture = ["testsrc2=s=640x360:r=30:d=120", "-c:v", "libx264", "-preset", "veryfast", "-crf", "34", "-pix_fmt", "yuv420p"]
    subprocess.run([*run, *picture, "-g", "150", "-keyint_min", "150", "-sc_threshold", "0", *pieces, f"{HERE}/v.mp4"], check=True)
    subprocess.run([*run, "sine=440:d=120:r=44100", "-c:a", "aac", "-b:a", "64k", *pieces, f"{HERE}/a.mp4"], check=True)


def index(name):
    """The list of one file, from its table of contents."""
    with open(f"{HERE}/{name}.mp4", "rb") as f:
        b = f.read()
    at = b.index(b"sidx") - 4
    size, version, scale = struct.unpack(">I4xBxxx4xI", b[at : at + 20])
    p = at + 20 + (8 if version == 0 else 16)
    count = struct.unpack(">H", b[p + 2 : p + 4])[0]
    p, offset = p + 4, at + size
    out = [f'#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:6\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXT-X-MAP:URI="{name}.mp4",BYTERANGE="{at}@0"']
    for i in range(count):
        n, long = struct.unpack(">II", b[p + i * 12 : p + i * 12 + 8])
        out.append(f"#EXTINF:{long / scale:.5f},\n#EXT-X-BYTERANGE:{n & 0x7FFFFFFF}@{offset}\n{name}.mp4")
        offset += n & 0x7FFFFFFF
    return "\n".join(out) + "\n#EXT-X-ENDLIST\n"


class Serve(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def do_GET(self):
        name = self.path.split("/")[-1].split("?")[0]
        if name == "all.m3u8":
            body = (
                '#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-INDEPENDENT-SEGMENTS\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Original",DEFAULT=YES,'
                'AUTOSELECT=YES,URI="a.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=500000,CODECS="avc1.64001e,mp4a.40.2",RESOLUTION=640x360,AUDIO="a"\nv.m3u8\n'
            ).encode()
        elif name.endswith(".m3u8"):
            body = index(name[0]).encode()
        elif os.path.exists(f"{HERE}/{name}"):
            with open(f"{HERE}/{name}", "rb") as f:
                body = f.read()
        else:
            self.send_response(404)
            self.send_header("Content-Length", "0")
            return self.end_headers()
        size, m = len(body), re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        self.send_response(206 if m else 200)
        if m:
            a, b = int(m[1]), min(int(m[2] or size - 1), size - 1)
            body = body[a : b + 1]
            self.send_header("Content-Range", f"bytes {a}-{b}/{size}")
        self.send_header("Content-Type", "application/vnd.apple.mpegurl" if name.endswith("m3u8") else "video/mp4")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            try:
                self.wfile.write(body)
            except OSError:
                pass

    do_HEAD = do_GET


if __name__ == "__main__":
    make()
    ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Serve).serve_forever()
