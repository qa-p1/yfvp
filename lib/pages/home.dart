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
import 'channels.dart';

/// One feed: the person's own from YouTube when they are signed in, and what is new from their channels when not.
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool? _wasIn;

  /// After this many it asks before it goes on.
  static const _enough = 60;
  int _room = _enough;

  FeedKind get _kind => context.app.account.signedIn ? FeedKind.mine : FeedKind.following;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool fresh = false}) async {
    if (!mounted) return;
    if (fresh) _room = _enough;
    await context.app.feeds.load(_kind, fresh: fresh);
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
        final f = app.feeds.lists[kind]!;
        final go = lib.unfinished.where((s) => s.video.id != app.ctl.video?.id).firstOrNull;
        // The one that can be gone on with stands above already.
        final r = app.rules.sift(
          f.videos.where((v) => v.id != go?.video.id).take(kind == FeedKind.following ? 150 : 9999),
        );
        final nobody = kind == FeedKind.following && lib.follows.isEmpty;
        final canMore = f.next != null && !f.loading && f.failure == null;
        return SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: () => _load(fresh: true),
            color: p.accent,
            backgroundColor: p.surface,
            child: ToTop(
              tab: 0,
              onTop: () => _load(fresh: true),
              builder: (c) => CustomScrollView(
                controller: c,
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
                              if (!context.yfWide)
                                SizedBox(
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
                                          style: YfType.numberSmall.copyWith(color: p.inkSoft),
                                        ),
                                      if (signed && lib.follows.isNotEmpty)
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
                                ),
                              const SizedBox(height: 8),
                              if (go != null && !nobody) ...[_GoOn(go), const SizedBox(height: 18)],
                            ],
                          ),
                        ),
                        if (nobody)
                          const SliverToBoxAdapter(child: NoChannels())
                        else
                          VideoGrid(count: r.show.length, builder: (_, i) => VideoCard(r.show[i])),
                        // Made only when it comes near, and that is the moment to ask for more.
                        SliverList.builder(
                          itemCount: nobody ? 0 : 1,
                          itemBuilder: (_, _) {
                            if (f.failure != null) return TroubleCard(f.failure!, again: () => _load(fresh: true));
                            if (canMore && r.show.length < _room) scheduleMicrotask(() => app.feeds.more(kind));
                            if (f.loading || canMore && r.show.length < _room) return const Waiting();
                            return FeedEnd(
                              title: kind == FeedKind.following ? 'That is everything new.' : 'That was a lot.',
                              text: kind == FeedKind.following
                                  ? 'New videos come when your channels make them.'
                                  : 'It does not go on for ever by itself. You decide if you want more.',
                              hidden: r.hidden,
                              more: f.next == null
                                  ? null
                                  : () {
                                      setState(() => _room = r.show.length + _enough);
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
        );
      },
    );
  }
}

/// The video somebody stopped in the middle of.
class _GoOn extends StatelessWidget {
  const _GoOn(this.s);
  final Seen s;

  @override
  Widget build(BuildContext context) {
    final app = context.app, p = context.yf, left = (s.video.seconds ?? 0) - s.pos;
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
                  Text(
                    'Go on, ${left < 60 ? 'under a minute' : longTime(left.round())} left',
                    style: YfType.caption.copyWith(color: p.inkSoft),
                  ),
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
