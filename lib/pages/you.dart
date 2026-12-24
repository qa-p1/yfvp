import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../data/library.dart';
import '../ui/app.dart';
import '../ui/menu.dart';
import '../ui/sheets.dart';
import 'bring.dart';
import 'features.dart';
import 'filters.dart';
import 'playing.dart';
import 'sign_in.dart';
import 'trust.dart';

class YouPage extends StatelessWidget {
  const YouPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib;
    return ListenableBuilder(
      listenable: Listenable.merge([lib, app.accountChanged]),
      builder: (context, _) {
        final p = context.yf, s = lib.settings, now = DateTime.now();
        final week = [for (var i = 6; i >= 0; i--) now.subtract(Duration(days: i))];
        final mins = [for (final d in week) (lib.days[Library.day(d)] ?? 0) / 60];
        final top = max(30.0, mins.reduce(max));
        final done = lib.seen.values.where((x) => x.done && now.difference(x.at).inDays < 7).length;
        final rules =
            [s.noShorts, s.noAi, s.noMembers, s.noWatched, s.noLive, s.calmTitles, s.noSpam].where((x) => x).length +
            lib.words.length +
            lib.blocked.length;
        return Blocks(
          title: 'You',
          back: false,
          children: [
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('Your week', style: YfType.title.copyWith(color: p.ink)),
                      ),
                      Text(
                        longTime((mins.fold(0.0, (a, b) => a + b) * 60).round()),
                        style: YfType.number.copyWith(color: p.ink),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 92,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      spacing: 8,
                      children: [
                        for (var i = 0; i < 7; i++)
                          Expanded(
                            child: Semantics(
                              label: '${mins[i].round()} minutes',
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                spacing: 5,
                                children: [
                                  Container(
                                    height: max(4, mins[i] / top * 66),
                                    decoration: BoxDecoration(
                                      color: i == 6 ? p.accent : p.accentSoft,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  Text(
                                    'MTWTFSS'[week[i].weekday - 1],
                                    style: YfType.caption.copyWith(color: p.inkSoft),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$done ${done == 1 ? 'video' : 'videos'} finished. yfvp skipped ${lib.skippedSeconds < 60 ? '${lib.skippedSeconds} seconds' : longTime(lib.skippedSeconds)} of sponsors so far.',
                    style: YfType.caption.copyWith(color: p.inkSoft),
                  ),
                ],
              ),
            ),
            YfCard.rows([
              YfRow(
                icon: Ph.user,
                title: 'Your YouTube',
                detail: app.account.signedIn ? 'Signed in on this device' : 'Not signed in. You do not have to be',
                onTap: () => openPage(context, const SignInPage()),
              ),
              YfRow(
                icon: Ph.lock,
                title: 'Check that yfvp keeps its word',
                detail: 'Who it talked to, and where it was built',
                onTap: () => openPage(context, const TrustPage()),
              ),
              YfRow(
                icon: Ph.funnel,
                title: 'What I never want to see',
                detail: '$rules ${rules == 1 ? 'rule' : 'rules'}',
                onTap: () => openPage(context, const FiltersPage()),
              ),
              YfRow(
                icon: Ph.gauge,
                title: 'How videos play',
                detail:
                    '${qualityText(s.quality)} on Wi-Fi, ${s.qualityMobile == 0 ? 'sound only' : qualityText(s.qualityMobile)} on mobile',
                onTap: () => openPage(context, const PlayingPage()),
              ),
              YfRow(
                icon: Ph.hourglass,
                title: 'My time',
                detail: s.dayLimit == null ? 'No limit' : 'A quiet note after ${s.dayLimit} minutes',
                onTap: () => openPage(context, const TimePage()),
              ),
            ]),
            YfCard.rows([
              YfRow(
                icon: Ph.export,
                title: 'Take everything with you',
                detail: 'One file: channels, playlists, history, rules',
                onTap: () => takeEverything(context),
              ),
              YfRow(
                icon: Ph.fileArrowDown,
                title: 'Bring a file',
                detail: 'From YouTube, NewPipe, FreeTube or another yfvp',
                onTap: () => openPage(context, const BringPage()),
              ),
              YfRow(
                icon: Ph.handSwipeRight,
                title: 'Everything it does',
                detail: 'And what your fingers can do',
                onTap: () => openPage(context, const FeaturesPage()),
              ),
            ]),
            const YfSection('Look'),
            YfSegmented<String>(
              values: const ['system', 'light', 'dark'],
              labels: const ['Like the device', 'Light', 'Dark'],
              value: s.look,
              onChanged: (v) => lib.set((s) => s.look = v),
            ),
            Text(
              'yfvp 1.0.0. Not made by YouTube or Google, and not connected to them.',
              textAlign: TextAlign.center,
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
          ],
        );
      },
    );
  }
}

class TimePage extends StatelessWidget {
  const TimePage({super.key});
  @override
  Widget build(BuildContext context) {
    final lib = context.app.lib;
    return ListenableBuilder(
      listenable: lib,
      builder: (context, _) {
        final p = context.yf, s = lib.settings;
        Widget limit(String title, int? v, double max, void Function(int? v) set) => YfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title, style: YfType.strong.copyWith(color: p.ink)),
                  ),
                  Text(v == null ? 'Never' : '$v min', style: YfType.number.copyWith(color: p.ink)),
                ],
              ),
              Slider(
                value: (v ?? 0).toDouble(),
                max: max,
                divisions: max ~/ 15,
                label: v == null ? 'Never' : '$v min',
                onChanged: (x) => set(x < 1 ? null : x.round()),
              ),
            ],
          ),
        );
        return Blocks(
          title: 'My time',
          children: [
            Text('A note, never a wall.', style: YfType.headline.copyWith(color: p.ink)),
            Text(
              'yfvp stops the video once and asks if you want to go on. It never locks you out.',
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
            limit('For a day', s.dayLimit, 300, (v) => lib.set((s) => s.dayLimit = v)),
            limit('Without a break', s.breakEvery, 180, (v) => lib.set((s) => s.breakEvery = v)),
            YfCard.rows([
              YfSwitchRow(
                icon: Ph.pause,
                title: 'Stop after each video',
                detail: 'The next one starts only from your queue',
                value: !s.nextByItself,
                onChanged: (v) => lib.set((s) => s.nextByItself = !v),
              ),
            ]),
          ],
        );
      },
    );
  }
}
