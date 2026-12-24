# Working on yfvp

The rules for working on the code and the docs of yfvp.

## Rules that never bend

- **Free and private.** No server of ours, no analytics, no ads. Everything goes through `lib/core/web.dart`, which writes it into the log that people can read in the app. The player's own loading of the video is the one exception, and the app says so.
- **Ask YouTube little.** Only for what the person opens. After "too many questions" everything waits.
- **Sign-in only on Google's own page.** yfvp never asks for a password. The key is kept in the safe of the device, never in a file or a backup.
- **No dead buttons.** What a device cannot do is hidden, or says why in one sentence.
- **Black and white.** The pictures are the only colour in the app.
- **One release.** Everything ships together. No 1.1.

## Code

- State is plain `ChangeNotifier`s, put together once in `lib/ui/app.dart`. Widgets read it and send wishes.
- Problems are a `Failure` with a plain sentence.
- `dart format` (page width 120), `flutter analyze` without a single note, `flutter test`.
- `test/recorded_test.dart` and `test/shots_test.dart` need folders that are not in this repository. Their first lines say which.
- Commits follow Conventional Commits. Every change people notice gets a line in `CHANGELOG.md`.

## Docs

Every README and document in yfdm, yfmp, yfme, yfph and yfvp follows this.

- **No tables.** Not in Markdown, not in HTML, and none faked with aligned text or code blocks. Use a short list with a bold lead word, a sentence, or small sections with headings.
- **README order:** app icon 96 px wide with alt text; `# name`; one bold sentence and one or two plain ones; one line saying it is free and where it runs; screenshots that exist and are current; What it does; Get it; How it works; Privacy; sections only this app needs; Build it; Where things are; The yf series; Licence.
- **Documents:** one `#` title, then a line saying what the document is for. Sentence case headings. Short paragraphs. Relative links that work. The same names for the same things in all five apps.
- **Words:** plain and calm. No hype, no emojis, no em dashes. App names are lowercase (yfdm, yfmp, yfme, yfph, yfvp), except in identifiers, file names and other literal values.
- **Changelog:** newest version first, `## <version>` headings, bullets.
