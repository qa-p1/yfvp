import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../player/ctl.dart';
import '../youtube/models.dart';
import 'app.dart';

/// A sheet over everything, also over the bar and the small player.
Future<T?> openSheet<T>(BuildContext context, {required WidgetBuilder builder}) =>
    showYfSheet<T>(Navigator.of(context, rootNavigator: true).context, builder: builder);

Future<void> openOutside(Uri u) async {
  await launchUrl(u, mode: LaunchMode.externalApplication);
}

String speedText(double s) => '${s.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}×';
String qualityText(int h) => switch (h) {
  >= 4320 => '8K',
  2160 => '4K',
  _ => '${h}p',
};

/// Speed, quality, voice, captions, repeat and the timer of the video that is on.
Future<void> showPlayerSheet(BuildContext context) {
  final app = context.app, ctl = app.ctl;
  return openSheet<void>(
    context,
    builder: (sheet) => Theme(
      data: Theme.of(sheet),
      child: ListenableBuilder(
        listenable: Listenable.merge([ctl, app.lib]),
        builder: (context, _) {
          final p = context.yf, st = ctl.stream, s = ctl.set;
          Widget head(String t, [String? note]) => Row(
            children: [
              Expanded(
                child: Text(t, style: YfType.title.copyWith(color: p.ink)),
              ),
              if (note != null) Text(note, style: YfType.number.copyWith(color: p.ink)),
            ],
          );
          final heights = st?.heights ?? const <int>[];
          final codecs = ctl.engine?.codecs ?? const <String>[];
          final can = heights
              .where(
                (h) => st!.formats.any(
                  (f) =>
                      f.isVideo && rung(f.width, f.height) == h && (codecs.any(f.codec.startsWith) || st.hls != null),
                ),
              )
              .toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (!(ctl.video?.live ?? false)) ...[
                head('Speed', speedText(ctl.speed)),
                Row(
                  spacing: 6,
                  children: [
                    YfIconButton(
                      icon: Ph.minus,
                      label: 'Slower',
                      filled: true,
                      onTap: () => ctl.setSpeed(ctl.speed - 0.05),
                    ),
                    Expanded(
                      child: Slider(
                        value: ctl.speed.clamp(0.25, 4),
                        min: 0.25,
                        max: 4,
                        divisions: 75,
                        label: speedText(ctl.speed),
                        onChanged: ctl.setSpeed,
                      ),
                    ),
                    YfIconButton(
                      icon: Ph.plus,
                      label: 'Faster',
                      filled: true,
                      onTap: () => ctl.setSpeed(ctl.speed + 0.05),
                    ),
                  ],
                ),
                YfChips<double>(
                  scroll: !context.yfWide,
                  value: ctl.speed,
                  choices: [
                    for (final x in const [0.5, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]) YfChoice(x, speedText(x)),
                  ],
                  onChanged: ctl.setSpeed,
                ),
                if (s.perChannel && ctl.video?.channelId != null)
                  Text('Remembered for this channel.', style: YfType.caption.copyWith(color: p.inkSoft)),
              ],
              if (can.isNotEmpty) ...[
                head(
                  'Quality',
                  ctl.size.isEmpty ? null : 'now ${qualityText(rung(ctl.size.width.round(), ctl.size.height.round()))}',
                ),
                YfChips<int>(
                  scroll: !context.yfWide,
                  value: ctl.quality ?? 0,
                  choices: [const YfChoice(0, 'By itself'), for (final h in can) YfChoice(h, qualityText(h))],
                  onChanged: (h) => ctl.setQuality(h == 0 ? null : h),
                ),
              ],
              if ((st?.captions ?? const []).isNotEmpty) ...[
                head('Captions'),
                YfChips<String>(
                  scroll: !context.yfWide,
                  value: !ctl.captionsOn ? '' : (ctl.captionInto != null ? 'into' : ctl.caption?.url ?? ''),
                  choices: [
                    const YfChoice('', 'Off'),
                    for (final c in st!.captions)
                      YfChoice(c.url, c.auto && !c.name.contains('auto') ? '${c.name}, by machine' : c.name),
                    if (!st.captions.any((c) => c.lang.split('-').first == s.captionLang))
                      YfChoice('into', '${languages[s.captionLang] ?? s.captionLang}, translated'),
                  ],
                  onChanged: (u) {
                    final into = u == 'into';
                    final c = into
                        ? ctl.caption ?? st.captions.first
                        : st.captions.where((c) => c.url == u).firstOrNull;
                    if ((c != null) != ctl.captionsOn) ctl.toggleCaptions();
                    if (c != null) ctl.useCaption(c, into: into ? s.captionLang : null);
                  },
                ),
              ],
              head(
                'Stop playing',
                ctl.sleepAt == null ? null : 'in ${clock(ctl.sleepAt!.difference(DateTime.now()).inSeconds)}',
              ),
              YfChips<int>(
                scroll: !context.yfWide,
                value: switch (ctl.sleep) {
                  Sleep.off => 0,
                  Sleep.end => -1,
                  Sleep.time => null,
                },
                choices: const [
                  YfChoice(0, 'Never'),
                  YfChoice(-1, 'After this video'),
                  YfChoice(15, '15 min'),
                  YfChoice(30, '30 min'),
                  YfChoice(45, '45 min'),
                  YfChoice(60, '1 hour'),
                ],
                onChanged: (m) => m == 0
                    ? ctl.setSleep(Sleep.off)
                    : (m < 0 ? ctl.setSleep(Sleep.end) : ctl.setSleep(Sleep.time, minutes: m)),
              ),
              YfCard.rows([
                YfSwitchRow(
                  icon: Ph.repeat,
                  title: 'Again from the start',
                  value: ctl.repeat,
                  onChanged: ctl.setRepeat,
                ),
                YfRow(
                  icon: Ph.repeatOnce,
                  title: 'Repeat a part',
                  detail: ctl.from == null
                      ? 'Tap at the start of it, then at the end'
                      : (ctl.to == null
                            ? 'From ${clock(ctl.from!)}. Tap where it ends'
                            : '${clock(ctl.from!)} to ${clock(ctl.to!)}. Tap to stop'),
                  onTap: () {
                    Navigator.pop(context);
                    ctl.markRepeat();
                  },
                ),
                YfSwitchRow(
                  icon: Ph.headphones,
                  title: 'Listen only',
                  detail: 'Far less data and battery',
                  value: ctl.listening,
                  onChanged: ctl.setListening,
                ),
                YfSwitchRow(
                  icon: Ph.skipForward,
                  title: 'Play on by itself',
                  detail: 'Something like this one, after your queue',
                  value: s.nextByItself,
                  onChanged: (v) => app.lib.set((s) => s.nextByItself = v),
                ),
              ]),
              if ((ctl.engine?.loudest ?? 1) > 1)
                YfSliderRow(
                  icon: Ph.speakerHigh,
                  label: 'Sound',
                  value: s.level * 100,
                  max: ctl.engine!.loudest * 100,
                  onChanged: (v) {
                    ctl.setLevel(v / 100);
                  },
                ),
            ],
          );
        },
      ),
    ),
  );
}

/// A question with one clear answer.
Future<bool> ask(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
  bool danger = true,
}) async =>
    await openSheet<bool>(
      context,
      builder: (c) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(title, style: YfType.heading.copyWith(color: c.yf.ink)),
          Text(text, style: YfType.body.copyWith(color: c.yf.inkSoft)),
          YfQuietButton(label: yes, danger: danger, onPage: true, onTap: () => Navigator.pop(c, true)),
          YfQuietButton(label: 'No', onPage: true, onTap: () => Navigator.pop(c, false)),
        ],
      ),
    ) ??
    false;
