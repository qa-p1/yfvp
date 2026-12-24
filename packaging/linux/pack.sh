#!/usr/bin/env bash
# Makes the .tar.gz, the .deb and the AppImage of a built yfvp.
#   packaging/linux/pack.sh <bundle> <version> <where to>
# It needs dpkg-dev, patchelf and curl. The AppImage tool comes from its own releases, always the same one, and is checked.
set -euo pipefail

bundle=$(realpath "$1")
version=$2
mkdir -p "$3"
out=$(realpath "$3")
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
id=io.github.qap1.yfvp

[ -x "$bundle/yfvp" ] || { echo "No yfvp in $bundle" >&2; exit 1; }

app=$work/yfvp
cp -a "$bundle" "$app"
cp "$root/LICENSE" "$app/"
cp "$root/linux/packaging/yfvp.png" "$app/"

# yfvp plays videos with the system's mpv, which may not come along: it is under the GPL. Ubuntu 22.04 calls its library libmpv.so.1 and
# everything newer libmpv.so.2, and the parts that yfvp uses are the same in both. So the loader is shown the newer one under the older
# name, in the places where systems keep it. A place that is not there is passed over.
n=0
places=
for at in /usr/lib/x86_64-linux-gnu /usr/lib64 /usr/lib /usr/lib/aarch64-linux-gnu; do
  n=$((n + 1))
  mkdir -p "$app/lib/mpv/$n"
  ln -s "$at/libmpv.so.2" "$app/lib/mpv/$n/libmpv.so.1"
  places="$places:\$ORIGIN/mpv/$n"
done
for lib in "$app"/lib/*.so; do
  if patchelf --print-needed "$lib" | grep -qx 'libmpv.so.1'; then patchelf --set-rpath "\$ORIGIN$places" "$lib"; fi
done

# ---- .tar.gz ----

cp "$here/README.txt" "$app/"
tar -C "$work" --owner=0 --group=0 -czf "$out/yfvp-linux-x64.tar.gz" yfvp
rm "$app/README.txt"

# ---- .deb ----

deb=$work/deb
mkdir -p "$deb/DEBIAN" "$deb/usr/lib" "$deb/usr/bin" "$deb/usr/share/applications" "$deb/usr/share/doc/yfvp" \
  "$deb/usr/share/icons/hicolor/512x512/apps"
cp -a "$app" "$deb/usr/lib/yfvp"
ln -s ../lib/yfvp/yfvp "$deb/usr/bin/yfvp"
sed 's,^Exec=yfvp,Exec=/usr/lib/yfvp/yfvp,' "$root/linux/packaging/$id.desktop" > "$deb/usr/share/applications/$id.desktop"
cp "$root/linux/packaging/yfvp.png" "$deb/usr/share/icons/hicolor/512x512/apps/$id.png"
cp "$root/LICENSE" "$deb/usr/share/doc/yfvp/copyright"
chmod -R u+rwX,go+rX,go-w "$deb"

# What it needs, read from what was built. Names that changed since are given as both.
mkdir -p "$work/debian"
printf 'Source: yfvp\n\nPackage: yfvp\nArchitecture: amd64\n' > "$work/debian/control"
mapfile -t built < <(find "$app" -type f \( -name '*.so' -o -name '*.so.*' -o -path "$app/yfvp" \))
needs=$(cd "$work" && dpkg-shlibdeps --ignore-missing-info -O -l"$app/lib" "${built[@]}" 2> "$work/deps.log" | sed -n 's/^shlibs:Depends=//p') \
  || { cat "$work/deps.log" >&2; exit 1; }
needs=$(sed -E 's/libmpv[12] ?(\([^)]*\))?/libmpv2 | libmpv1/' <<< "$needs")
cat > "$deb/DEBIAN/control" <<CONTROL
Package: yfvp
Version: $version
Section: video
Priority: optional
Architecture: amd64
Installed-Size: $(du -sk "$deb/usr" | cut -f1)
Depends: $needs
Recommends: gnome-keyring | kwalletmanager
Maintainer: qa-p1 <https://github.com/qa-p1/yfvp>
Homepage: https://github.com/qa-p1/yfvp
Description: Every video, none of the noise
 A player for YouTube and for your own files, without ads, that keeps playing
 when you leave. No account needed and no server of its own.
CONTROL
dpkg-deb --root-owner-group -Zxz --build "$deb" "$out/yfvp-linux-amd64.deb" > /dev/null

# ---- AppImage ----

tools=${YFVP_TOOLS:-$root/tool/cache}
mkdir -p "$tools"
get() { # file, address, SHA-256
  [ -f "$tools/$1" ] || curl -fsSL --retry 5 -o "$tools/$1" "$2"
  echo "$3  $tools/$1" | sha256sum -c --quiet || { rm -f "$tools/$1"; echo "$1 is not the file that was checked" >&2; exit 1; }
}
get appimagetool https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage \
  ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
get appimage-runtime https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64 \
  2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
chmod +x "$tools/appimagetool"

image=$work/yfvp.AppDir
mkdir -p "$image/usr/lib" "$image/usr/share/applications" "$image/usr/share/icons/hicolor/512x512/apps"
cp -a "$app" "$image/usr/lib/yfvp"
cp "$here/AppRun" "$image/AppRun"
chmod 755 "$image/AppRun"
cp "$root/linux/packaging/$id.desktop" "$image/"
cp "$root/linux/packaging/$id.desktop" "$image/usr/share/applications/"
cp "$root/linux/packaging/yfvp.png" "$image/$id.png"
cp "$root/linux/packaging/yfvp.png" "$image/usr/share/icons/hicolor/512x512/apps/$id.png"
ln -s "$id.png" "$image/.DirIcon"
# Machines that build have no FUSE, which an AppImage opens itself with.
APPIMAGE_EXTRACT_AND_RUN=1 ARCH=x86_64 "$tools/appimagetool" --no-appstream --runtime-file "$tools/appimage-runtime" \
  "$image" "$out/yfvp-linux-x86_64.AppImage" > "$work/image.log" 2>&1 || { cat "$work/image.log" >&2; exit 1; }
chmod +x "$out/yfvp-linux-x86_64.AppImage"

ls -l "$out"
