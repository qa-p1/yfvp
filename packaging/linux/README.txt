yfvp: every video, none of the noise

Start it:   ./yfvp
A file:     ./yfvp holiday.mkv

It can stay in any folder. It uses libraries that most desktops have. If it does not start, a terminal says which one is missing:
  Debian, Ubuntu, Mint   take the .deb instead, it brings them along
  Fedora                 sudo dnf install mpv-libs libsecret
  Arch                   sudo pacman -S mpv libsecret

Your library is in ~/.local/share/io.github.qap1.yfvp. Removing this folder leaves it alone.

https://github.com/qa-p1/yfvp
