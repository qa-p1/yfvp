import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../data/library.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/pieces.dart';
import '../ui/sheets.dart';

enum _Which { all, open, shorts }

/// What was watched, day by day.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  _Which _which = _Which.all;
  String _q = '';

  static const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static String _name(DateTime d) {
    final now = DateTime.now();
    final n = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
    if (n <= 0) return 'Today';
    if (n == 1) return 'Yesterday';
    if (n < 7) return _days[d.weekday - 1];
    return '${d.day} ${_months[d.month - 1]}${d.year == now.year ? '' : ' ${d.year}'}';
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib, p = context.yf;
    return ListenableBuilder(
      listenable: lib,
      builder: (context, _) {
        final all = lib.history;
        final shorts = all.any((s) => s.video.short);
        final l = [
          for (final s in all)
            if (switch (_which) {
                  _Which.all => true,
                  _Which.open => !s.done && !s.video.live && !s.video.short,
                  _Which.shorts => s.video.short,
                } &&
                (_q.isEmpty || '${s.video.title} ${s.video.channel}'.toLowerCase().contains(_q)))
              s,
        ];
        final days = <String, List<Seen>>{};
        for (final s in l) {
          (days[_name(s.at)] ??= []).add(s);
        }
        return ShelfPage(
          title: 'History',
          actions: [
            if (all.isNotEmpty)
              YfIconButton(
                icon: Ph.trash,
                label: 'Forget all of it',
                onTap: () async {
                  if (await ask(
                    context,
                    title: 'Forget what you watched?',
                    text: 'Where you stopped and what you searched for go too. Playlists and channels stay.',
                    yes: 'Forget it',
                  ))
                    lib.clearHistory();
                },
              ),
          ],
          slivers: [
            if (all.isEmpty)
              const SliverToBoxAdapter(
                child: YfEmpty(
                  icon: Ph.clockCounterClockwise,
                  title: 'Nothing watched yet.',
                  detail: 'What you watch is remembered here, on this device.',
                ),
              )
            else
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    YfField(
                      hint: 'Find something you watched',
                      icon: Ph.magnifyingGlass,
                      onPage: true,
                      onChanged: (t) => setState(() => _q = t.trim().toLowerCase()),
                    ),
                    YfChips<_Which>(
                      scroll: true,
                      value: _which,
                      choices: [
                        const YfChoice(_Which.all, 'All'),
                        const YfChoice(_Which.open, 'Not finished'),
                        if (shorts) const YfChoice(_Which.shorts, 'Shorts'),
                      ],
                      onChanged: (w) => setState(() => _which = w),
                    ),
                  ],
                ),
              ),
            if (all.isNotEmpty && l.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _q.isEmpty ? 'Nothing of this kind.' : 'You did not watch anything called that.',
                    textAlign: TextAlign.center,
                    style: YfType.body.copyWith(color: p.inkSoft),
                  ),
                ),
              ),
            for (final d in days.entries) ...[
              SliverToBoxAdapter(
                child: Padding(padding: const EdgeInsets.only(top: 14, bottom: 4), child: Head(d.key)),
              ),
              SliverList.separated(
                itemCount: d.value.length,
                separatorBuilder: (_, _) => const SizedBox(height: 14),
                itemBuilder: (context, i) {
                  final s = d.value[i], v = s.video, left = (v.seconds ?? 0) - s.pos;
                  return SwipeAway(
                    id: v.id,
                    label: 'Forget',
                    onGone: () {
                      lib.forgetSeen(v.id);
                      app.ctl.say('Forgotten.', action: 'Undo', run: () => lib.rememberSeen(s));
                    },
                    child: VideoRow(
                      v,
                      line: [
                        if (v.channel.isNotEmpty) v.channel,
                        if (s.done)
                          'finished'
                        else if (v.seconds != null && !v.live)
                          '${left < 60 ? 'under a minute' : longTime(left.round())} left',
                      ].join(', '),
                    ),
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }
}
