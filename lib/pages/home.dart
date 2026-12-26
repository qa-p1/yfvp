import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../data/feed.dart';
import '../data/library.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/menu.dart';
import '../ui/pieces.dart';
import '../youtube/models.dart';
import 'channels.dart';
import 'library.dart' show LaterPage;

/// The person's own feed from YouTube when they are signed in, and what is new from their channels when not. Between the
/// videos stand short rows out of what the app knows already, so nothing more is asked for them.
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

/// One of the small buttons that leave only a part of the feed.
typedef _Pick = ({String name, bool Function(Video v) has});

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  bool? _wasIn;

  /// After this many it asks before it goes on.
  static const _enough = 60;
  int _room = _enough;

  /// The part that is shown, by its name, and how often it looked for more of it by itself.
  String? _only;
  int _looked = 0;
  ScrollController? _scroll;

  FeedKind get _kind => context.app.account.signedIn ? FeedKind.mine : FeedKind.following;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A phone keeps an app open for days. Who comes back after an hour finds something new.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed || !mounted) return;
    final app = context.app, at = app.feeds.lists[_kind]!.at;
    if (app.tab.value != 0 || app.ctl.shown || at == null || DateTime.now().difference(at).inMinutes < 60) return;
    unawaited(_load());
  }

  /// Somewhere further down. What is new must not push the videos away then.
  bool get _reading => (_scroll?.hasClients ?? false) && _scroll!.offset > 120;

  Future<void> _load({bool fresh = false}) async {
    if (!mounted) return;
    if (fresh) _room = _enough;
    await context.app.feeds.load(_kind, fresh: fresh, reading: () => mounted && _reading);
  }

  void _take(FeedKind k) {
    if (_scroll?.hasClients ?? false) _scroll!.jumpTo(0);
    _room = _enough;
    context.app.feeds.take(k);
  }

  /// Only what is really in the feed, and never one that would change nothing.
  List<_Pick> _picks(FeedList f, List<Video> all) {
    final lib = context.app.lib, now = DateTime.now();
    final l = <_Pick>[
      for (final e in f.shelves.entries.take(10)) (name: e.key, has: (Video v) => e.value.contains(v.id)),
      if (_kind == FeedKind.following)
        for (final g in lib.groups) (name: g.name, has: (Video v) => g.channels.contains(v.channelId)),
      (name: 'Live now', has: (v) => v.live),
      (name: 'From today', has: (v) => v.at != null && now.difference(v.at!).inHours < 24),
      (name: 'Not started', has: (v) => !lib.seen.containsKey(v.id)),
      (name: 'Under 10 min', has: (v) => !v.live && (v.seconds ?? 600) < 600),
      (name: 'Over 30 min', has: (v) => !v.live && (v.seconds ?? 0) > 1800),
    ];
    return l.where((p) {
      final n = all.where(p.has).length;
      return n > (p.name == 'Live now' ? 0 : 1) && n < all.length;
    }).toList();
  }

  /// Older videos of the channels somebody watches most, which they have not seen. Two of a channel at most.
  List<Video> _missed(Library lib, List<Video> new_) {
    final often = <String, int>{}, now = DateTime.now();
    for (final s in lib.seen.values) {
      if (s.video.channelId case final id? when now.difference(s.at).inDays < 60) often[id] = (often[id] ?? 0) + 1;
    }
    final l = [
      for (final v in new_)
        if (v.at case final at?
            when often.containsKey(v.channelId) &&
                !v.short &&
                !lib.seen.containsKey(v.id) &&
                now.difference(at).inHours > 48 &&
                now.difference(at).inDays < 30)
          v,
    ]..sort((a, b) => often[b.channelId]!.compareTo(often[a.channelId]!));
    final each = <String?, int>{};
    return l.where((v) => (each[v.channelId] = (each[v.channelId] ?? 0) + 1) < 3).take(12).toList();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib, p = context.yf;
    return ListenableBuilder(
      listenable: Listenable.merge([app.feeds, lib, app.accountChanged]),
      builder: (context, _) {
        final signed = app.account.signedIn, kind = _kind;
        if (_wasIn != null && _wasIn != signed) WidgetsBinding.instance.addPostFrameCallback((_) => _load(fresh: true));
        _wasIn = signed;
        final f = app.feeds.lists[kind]!, following = app.feeds.lists[FeedKind.following]!;
        final begun = lib.unfinished.where((s) => s.video.id != app.ctl.video?.id).toList();
        final nobody = kind == FeedKind.following && lib.follows.isEmpty;
        final all = app.rules.sift(f.videos.take(kind == FeedKind.following ? 150 : 9999));
        final picks = _picks(f, all.show), pick = picks.where((x) => x.name == _only).firstOrNull;
        final missed = pick == null ? app.rules.sift(_missed(lib, following.videos)).show : const <Video>[];
        final later = lib.later.where((v) => !(lib.seen[v.id]?.done ?? false)).take(12).toList();
        final rows = [
          if (pick == null) ...[
            // The newest one stands above already.
            if (begun.length > 2)
              _Row('Not finished yet', [for (final s in begun.skip(1).take(12)) (s.video, _left(s))]),
            if (missed.length > 2) _Row('You may have missed', [for (final v in missed) (v, null)]),
            if (later.length > 1)
              _Row('For later', [for (final v in later) (v, null)], onTap: () => openPage(context, const LaterPage())),
          ],
        ];
        final above = {if (begun.firstOrNull case final s?) s.video.id, for (final r in rows) ...r.ids};
        // What stands in one of the rows is not shown twice.
        final show = pick == null
            ? all.show.where((v) => !above.contains(v.id)).toList()
            : all.show.where(pick.has).toList();
        final canMore = f.next != null && !f.loading && f.failure == null;
        final byItself = canMore && show.length < _room && (pick == null || _looked < 2);
        final now = lib.follows.length > 2 ? channelsNow(context) : null;
        return SafeArea(
          bottom: false,
          child: Stack(
            children: [
              RefreshIndicator(
                onRefresh: () => _load(fresh: true),
                color: p.accent,
                backgroundColor: p.surface,
                child: ToTop(
                  tab: 0,
                  onTop: () => _load(fresh: true),
                  builder: (c) => CustomScrollView(
                    controller: _scroll = c,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(20, 8, 20, bottomRoom(context)),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (!context.yfWide) _bar(context, kind, f),
                                  const SizedBox(height: 8),
                                  if (now != null) ...[
                                    ToEdge(height: 98, child: FaceRail(now.order.take(30).toList(), fresh: now.fresh)),
                                    const SizedBox(height: 10),
                                  ],
                                  if (begun.isNotEmpty && !nobody) ...[
                                    _GoOn(begun.first, line: 'Go on, ${_left(begun.first)}'),
                                    const SizedBox(height: 14),
                                  ],
                                  if (picks.isNotEmpty) ...[
                                    YfChips<String?>(
                                      scroll: true,
                                      value: pick?.name,
                                      choices: [
                                        const YfChoice(null, 'All'),
                                        for (final x in picks) YfChoice(x.name, x.name),
                                      ],
                                      onChanged: (n) => setState(() {
                                        _only = n;
                                        _looked = 0;
                                        _room = _enough;
                                      }),
                                    ),
                                    const SizedBox(height: 16),
                                  ],
                                ],
                              ),
                            ),
                            if (nobody)
                              const SliverToBoxAdapter(child: NoChannels())
                            else if (show.isEmpty && f.loading)
                              const SliverToBoxAdapter(child: Holes())
                            else
                              _Mixed(videos: show, rows: rows),
                            // Made only when it comes near, and that is the moment to ask for more.
                            SliverList.builder(
                              itemCount: nobody || show.isEmpty && f.loading ? 0 : 1,
                              itemBuilder: (_, _) {
                                if (f.failure != null) return TroubleCard(f.failure!, again: () => _load(fresh: true));
                                if (byItself) {
                                  scheduleMicrotask(() {
                                    if (f.loading) return;
                                    _looked++;
                                    app.feeds.more(kind);
                                  });
                                }
                                if (f.loading || byItself) return const Waiting();
                                return FeedEnd(
                                  title: pick != null
                                      ? 'That is all of it here.'
                                      : kind == FeedKind.following
                                      ? 'That is everything new.'
                                      : 'That was a lot.',
                                  text: kind == FeedKind.following
                                      ? 'New videos come when your channels make them.'
                                      : 'It does not go on for ever by itself. You decide if you want more.',
                                  hidden: all.hidden,
                                  more: f.next == null
                                      ? null
                                      : () {
                                          setState(() {
                                            _room = show.length + _enough;
                                            _looked = 0;
                                          });
                                          app.feeds.more(kind);
                                        },
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 8,
                left: 0,
                right: 0,
                child: Center(
                  child: _News(on: f.waiting != null, onTap: () => _take(kind)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _bar(BuildContext context, FeedKind kind, FeedList f) {
    final app = context.app;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          ListenableBuilder(
            listenable: app.ctl,
            builder: (_, _) => YfWordmark('yfvp', live: app.ctl.playing),
          ),
          const Spacer(),
          if (kind == FeedKind.following && f.loading && app.feeds.progress.$2 > 0)
            Text(
              '${app.feeds.progress.$1} of ${app.feeds.progress.$2}',
              style: YfType.numberSmall.copyWith(color: context.yf.inkSoft),
            ),
          if (app.lib.follows.isNotEmpty)
            Transform.translate(
              offset: const Offset(10, 0),
              child: YfIconButton(
                icon: Ph.users,
                label: 'New from your channels',
                onTap: () => openPage(context, const ChannelsPage()),
              ),
            ),
        ],
      ),
    );
  }
}

/// `12 min left`.
String _left(Seen s) {
  final left = (s.video.seconds ?? 0) - s.pos;
  return '${left < 60 ? 'under a minute' : longTime(left.round())} left';
}

/// A short row of videos between the others.
class _Row extends StatelessWidget {
  const _Row(this.title, this.videos, {this.onTap});
  final String title;

  /// With what stands below its name. Nothing: who made it and when.
  final List<(Video, String?)> videos;
  final VoidCallback? onTap;

  Iterable<String> get ids => videos.map((x) => x.$1.id);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Head(title, onTap: onTap),
        ToEdge(
          height: 172,
          child: Rail(
            height: 168,
            count: videos.length,
            builder: (_, i) {
              final (v, line) = videos[i];
              return RailVideo(
                v,
                line: line ?? [if (v.channel.isNotEmpty) v.channel, if (v.at != null) ago(v.at!)].join(', '),
              );
            },
          ),
        ),
      ],
    ),
  );
}

/// The videos, with a row after every few of them.
class _Mixed extends StatelessWidget {
  const _Mixed({required this.videos, required this.rows});
  final List<Video> videos;
  final List<Widget> rows;
  static const _after = [3, 8, 14];

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, c) {
      final cols = VideoGrid.columns(c.crossAxisExtent), slivers = <Widget>[];
      var from = 0;
      Widget part(int a, int b) =>
          VideoGrid(key: ValueKey(a), count: b - a, builder: (_, i) => VideoCard(videos[a + i]));
      for (final (i, row) in rows.indexed) {
        // Only behind full lines, so that no hole stays beside the last video.
        final to = ((_after[i] / cols).ceil() * cols).clamp(from, videos.length);
        if (to > from) slivers.add(part(from, to));
        slivers.add(SliverToBoxAdapter(child: row));
        from = to;
      }
      if (from < videos.length) slivers.add(part(from, videos.length));
      return SliverMainAxisGroup(slivers: slivers);
    },
  );
}

/// Newer videos are here. They come when somebody taps this, and not under a finger.
class _News extends StatelessWidget {
  const _News({required this.on, required this.onTap});
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, calm = context.yfCalm;
    return IgnorePointer(
      ignoring: !on,
      child: ExcludeSemantics(
        excluding: !on,
        child: AnimatedSlide(
          offset: Offset(0, on ? 0 : -1.6),
          duration: calm ? Duration.zero : YfMotion.standard,
          curve: YfMotion.curve,
          child: AnimatedOpacity(
            opacity: on ? 1 : 0,
            duration: calm ? Duration.zero : YfMotion.quick,
            child: YfPress(
              onTap: onTap,
              radius: 22,
              color: p.accent,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 7,
                  children: [
                    Icon(Ph.arrowUp, size: 17, color: p.onAccent),
                    Text('New videos', style: YfType.strong.copyWith(color: p.onAccent)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The video somebody stopped in the middle of.
class _GoOn extends StatelessWidget {
  const _GoOn(this.s, {required this.line});
  final Seen s;
  final String line;

  @override
  Widget build(BuildContext context) {
    final app = context.app, p = context.yf;
    return YfPress(
      onTap: () => app.ctl.open(s.video),
      onLongPress: () => showVideoMenu(context, s.video),
      radius: 18,
      color: p.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
        child: Row(
          spacing: 12,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 92,
                height: 52,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Pic(s.video.mine ? null : s.video.thumb),
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: FractionallySizedBox(
                        widthFactor: s.part.clamp(0.03, 1),
                        child: Container(height: 4, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    app.rules.title(s.video),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.strong.copyWith(color: p.ink),
                  ),
                  Text(line, style: YfType.caption.copyWith(color: p.inkSoft)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Icon(PhFill.play, size: 20, color: p.ink),
            ),
          ],
        ),
      ),
    );
  }
}
