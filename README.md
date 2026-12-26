<img src="assets/icon/icon.png" width="96" alt="yfvp icon">

# yfvp

**Every video. None of the noise.** A player for YouTube and for your own files, without ads, that keeps playing when you leave.

Free, open source, no account needed, no ads. It runs on Android, iPhone and iPad, Windows, Mac and Linux.

<p>
  <img src="assets/readme/start.png" width="230" alt="The first page: Every video. None of the noise.">
  <img src="assets/readme/fingers.png" width="230" alt="The page that lists what your fingers can do">
  <img src="assets/readme/check.png" width="230" alt="The page that shows who yfvp talked to">
</p>

## What it does

- **Fingers:** hold the video for double speed, swipe up to keep it, swipe down to end it. Tap twice to jump, slide to go through the video, pinch to fill the screen, swipe down to make it small.
- **When you leave:** picture in picture, sound with the screen off, and buttons on the lock screen, headphones and in the car.
- **Beside the video:** on the whole screen too, chapters with pictures, what comes next, comments, words and the description.
- **Skipping:** sponsors, intros and "subscribe" parts, marked by the people of SponsorBlock. Chapters, and the part others watched most.
- **Your feed:** only your real YouTube feed if you sign in, or what is new from your channels, newest first, with an end.
- **Never see:** Shorts, videos made by AI, members only, words and channels you choose. Every list says how many it left out.
- **Words:** the whole text beside the video, search inside it, and always the original voice instead of a dubbed one.
- **Keeping:** open videos like tabs, a queue, playlists, watch later, and saved videos for a trip.
- **Dislikes:** the number is back, from Return YouTube Dislike.
- **Your own files:** MKV, AVI, MOV, MP3 and the rest, with subtitles beside them.

## Get it

Take the file for your device from the [releases](https://github.com/qa-p1/yfvp/releases).

- **Android 7 or later:** `yfvp-android-arm64.apk`, or `yfvp-android-universal.apk` if that does not fit.
- **iPhone and iPad, iOS 15 or later:** `yfvp-ios-unsigned.ipa`. It is unsigned, so it needs a sideloading tool such as AltStore, SideStore or Sideloadly.
- **Windows 10 or later:** `yfvp-windows-setup.exe`, or `yfvp-windows-x64.zip` without installing.
- **macOS:** `yfvp-macos.dmg`.
- **Linux:** `yfvp-linux-amd64.deb`, `yfvp-linux-x86_64.AppImage` or `yfvp-linux-x64.tar.gz`.

## How it works

- **Flutter** draws every screen on every device.
- **No server:** your device asks YouTube directly, only for the video you tap and the one that follows it.
- **On an iPhone** Apple's own player plays the video, so picture in picture, AirPlay and the lock screen work the way they do everywhere. Everything else is played by mpv.
- **The colours** behind the page come from the small preview pictures of the video.

## Privacy

yfvp has no server, no account of its own, no ads and no analytics.

- **It talks to:** YouTube, SponsorBlock (four letters of a scrambled code, never the video), Return YouTube Dislike (which video), and Google only if you sign in. The last two services can be switched off.
- **Check it yourself:** a page in the app lists every address it talked to, and the exact code it was built from.
- **Signing in** happens on Google's own page in your browser. yfvp never sees the password. The key stays in the safe of the device and is never in a backup.
- **What nobody can promise:** YouTube still sees your internet address, like in a browser. Google does not allow apps like this one.

## Build it

You need Flutter 3.50.3, and a Mac with Xcode for the iPhone app.

```sh
flutter pub get
flutter build ios --release --no-codesign
```

Checks before a commit:

```sh
dart format --set-exit-if-changed lib test
flutter analyze
flutter test
```

The rules are in [AGENTS.md](AGENTS.md).

## Where things are

- `lib/youtube/`: asking YouTube and reading its answers, captions, SponsorBlock, dislikes and the sign-in.
- `lib/player/`: the two players, and what happens around a video.
- `lib/data/`: the library, the rules, the feeds, saved videos, and files from other apps.
- `lib/ui/` and `lib/pages/`: everything you see.
- `lib/core/`: the one door to the internet, with its log.
- `ios/Runner/Player.swift`: Apple's player.
- `packages/yf_kit/`: the [design that all yf apps share](packages/yf_kit/README.md). It is not changed here.

## The yf series

- [yfdm](https://github.com/qa-p1/yfdm): your fav download manager.
- [yfmp](https://github.com/qa-p1/yfmp): your fav music player.
- [yfme](https://github.com/qa-p1/yfme): your fav me, one private chat with yourself.
- [yfph](https://github.com/qa-p1/yfph): your phone as the hardware your computer is missing.
- [yfvp](https://github.com/qa-p1/yfvp): your fav video player.

## Licence

[MIT](LICENSE). yfvp is not made by YouTube or Google, and not connected to them.
