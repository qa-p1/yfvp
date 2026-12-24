#!/usr/bin/env bash
# What building yfvp on Ubuntu needs.
set -euo pipefail
# A mirror that hangs must not hold a build for an hour.
again() { for _ in 1 2 3; do sudo timeout -k 10 300 "$@" && return; sleep 5; done; return 1; }
again apt-get update -q
again apt-get install -y -q libgtk-3-dev libx11-dev libxi-dev openbox ninja-build clang cmake pkg-config liblzma-dev libmpv-dev libsecret-1-dev xvfb x11-apps \
  imagemagick patchelf dpkg-dev desktop-file-utils dbus-x11
