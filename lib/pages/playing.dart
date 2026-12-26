import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../data/settings.dart';
import '../ui/app.dart';
import '../ui/sheets.dart';
import 'filters.dart';

class PlayingPage extends StatelessWidget {
  const PlayingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib;
    return ListenableBuilder(
      listenable: lib,
      builder: (context, _) {
        final p = context.yf, s = lib.settings;
        void set(void Function(Settings s) f) {
          lib.set(f);
          app.ctl.choicesChanged();
        }

        Widget named(String t, Widget w, [String? note]) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(t, style: YfType.strong.copyWith(color: p.ink)),
            w,
            if (note != null) Text(note, style: YfType.caption.copyWith(color: p.inkSoft)),
          ],
        );
        YfChips<T> chips<T>(T v, Map<T, String> all, ValueChanged<T> on) => YfChips<T>(
          inCard: true,
          value: v,
          choices: [for (final e in all.entries) YfChoice(e.key, e.value)],
          onChanged: on,
        );
        Widget sw(IconData i, String t, String? d, bool v, void Function(Settings s, bool v) f) =>
            YfSwitchRow(icon: i, title: t, detail: d, value: v, onChanged: (x) => set((s) => f(s, x)));
        return Blocks(
          title: 'How videos play',
          children: [
            const YfSection('Quality'),
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  named(
                    'On Wi-Fi',
                    chips(s.quality, const {
                      4320: 'Best',
                      2160: '4K',
                      1440: '1440p',
                      1080: '1080p',
                      720: '720p',
                    }, (v) => set((s) => s.quality = v)),
                  ),
                  named(
                    'On mobile data',
                    chips(s.qualityMobile, const {
                      1080: '1080p',
                      720: '720p',
                      480: '480p',
                      360: '360p',
                    }, (v) => set((s) => s.qualityMobile = v)),
                    'It starts at once with less and climbs up to this.',
                  ),
                  sw(
                    Ph.downloadSimple,
                    'Download only on Wi-Fi',
                    'On mobile data downloads wait',
                    s.downloadWifi,
                    (s, v) => s.downloadWifi = v,
                  ),
                ],
              ),
            ),
            const YfSection('When I leave the app'),
            YfCard.rows([
              sw(
                Ph.pictureInPicture,
                'Keep it in a small window',
                'Picture in picture, by itself when you go home',
                s.pip,
                (s, v) => s.pip = v,
              ),
              sw(
                Ph.moon,
                'Keep playing with the screen off',
                'With buttons on the lock screen and headphones',
                s.background,
                (s, v) => s.background = v,
              ),
            ]),
            const YfSection('Fingers'),
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  sw(Ph.hand, 'Hold, double tap, slide', null, s.gestures, (s, v) => s.gestures = v),
                  if (s.gestures) ...[
                    sw(
                      Ph.arrowsHorizontal,
                      'Slide sideways to go through the video',
                      null,
                      s.slideSeek,
                      (s, v) => s.slideSeek = v,
                    ),
                    named(
                      'Holding plays at',
                      chips(s.holdSpeed, {
                        1.5: '1.5×',
                        2.0: '2×',
                        2.5: '2.5×',
                        3.0: '3×',
                        4.0: '4×',
                      }, (v) => set((s) => s.holdSpeed = v)),
                      'Swipe up while holding to keep it. Swipe down to end it.',
                    ),
                  ],
                  named(
                    'Double tap jumps',
                    chips(s.jump, const {5: '5 s', 10: '10 s', 15: '15 s', 30: '30 s'}, (v) => set((s) => s.jump = v)),
                  ),
                  sw(Ph.deviceRotate, 'Turn the phone for the whole screen', null, s.rotate, (s, v) => s.rotate = v),
                ],
              ),
            ),
            const YfSection('Speed'),
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  named(
                    'Every video starts at',
                    chips(s.speed, {
                      for (final x in const [1.0, 1.25, 1.5, 1.75, 2.0]) x: speedText(x),
                    }, (v) => set((s) => s.speed = v)),
                  ),
                  sw(
                    Ph.users,
                    'Remember it for each channel',
                    'Captions too',
                    s.perChannel,
                    (s, v) => s.perChannel = v,
                  ),
                ],
              ),
            ),
            const YfSection('Sound and words'),
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  sw(
                    Ph.translate,
                    'Always the original voice',
                    'Never a computer voice in another language',
                    s.original,
                    (s, v) => s.original = v,
                  ),
                  sw(
                    Ph.equalizer,
                    'All videos equally loud',
                    'Loud ones are turned down',
                    s.even,
                    (s, v) => s.even = v,
                  ),
                  sw(Ph.closedCaptioning, 'Captions', null, s.captions, (s, v) => s.captions = v),
                  named(
                    'In this language, when there is one',
                    chips(s.captionLang, languages, (v) => set((s) => s.captionLang = v)),
                  ),
                  sw(
                    Ph.translate,
                    'Translate them when there are none',
                    'YouTube does it, by machine',
                    s.captionInto,
                    (s, v) => s.captionInto = v,
                  ),
                  YfSliderRow(
                    icon: Ph.textAa,
                    label: 'Size',
                    value: s.captionSize,
                    min: 12,
                    max: 30,
                    unit: '',
                    onChanged: (v) => set((s) => s.captionSize = v.roundToDouble()),
                  ),
                  sw(Ph.rectangle, 'A dark box behind them', null, s.captionBox, (s, v) => s.captionBox = v),
                ],
              ),
            ),
            const YfSection('More'),
            YfCard.rows([
              sw(Ph.arrowCounterClockwise, 'Go on where I stopped', null, s.resume, (s, v) => s.resume = v),
              sw(
                Ph.chartLine,
                'Show what others watched most',
                'A small hill over the timeline',
                s.heat,
                (s, v) => s.heat = v,
              ),
              sw(
                Ph.sparkle,
                'A glow around the video',
                'Also beside it on the whole screen',
                s.glow,
                (s, v) => s.glow = v,
              ),
              sw(Ph.sunDim, 'HDR where a video has it', null, s.hdr, (s, v) => s.hdr = v),
            ]),
          ],
        );
      },
    );
  }
}
