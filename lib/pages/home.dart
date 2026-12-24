import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../data/feed.dart';
import '../data/rules.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/menu.dart';
import '../youtube/models.dart';
import 'bring.dart';
import 'filters.dart';
import 'playlist.dart' show bottomRoom;
import 'sign_in.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late FeedKind _kind = context.app.account.signedIn ? FeedKind.mine : FeedKind.following;
  String? _group;
  bool? _wasIn;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _go(_kind));
  }

  void _go(FeedKind k, {bool fresh = false}) {
    if (!mounted) return;
    setState(() => _kind = k);
    context.app.feeds.load(k, fresh: fresh);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib, p = context.yf;
    return ListenableBuilder(
      listenable: Listenable.merge([app.feeds, lib, app.accountChanged]),
      builder: (context, _) {
        final signed = app.account.signedIn;
        if (_wasIn != null && _wasIn != signed) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _go(signed ? FeedKind.mine : FeedKind.following, fresh: true),
          );
        }
        _wasIn = signed;
        final f = app.feeds.lists[_kind]!;
        var all = f.videos;
        final group = lib.groups.where((g) => g.name == _group).firstOrNull;
        if (_kind == FeedKind.following && group != null)
          all = all.where((v) => group.channels.contains(v.channelId)).toList();
        if (_kind == FeedKind.following) all = all.take(150).toList();
        final r = app.rules.sift(all);
        final go = lib.unfinished.where((s) => s.video.id != app.ctl.video?.id).firstOrNull;
        final empty = _kind == FeedKind.following
            ? lib.follows.isEmpty
            : (_kind == FeedKind.discover && f.videos.isEmpty && !f.loading && f.failure == null);
        return SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: () => app.feeds.load(_kind, fresh: true),
            color: p.accent,
            backgroundColor: p.surface,
            child: CustomScrollView(
              key: PageStorageKey(_kind),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, bottomRoom(context)),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 14,
                          children: [
                            if (!context.yfWide)
                              SizedBox(
                                height: 44,
                                child: Row(
                                  children: [
                                    ListenableBuilder(
                                      listenable: app.ctl,
                                      builder: (_, _) => YfWordmark('yfvp', live: app.ctl.playing),
                                    ),
                                    const Spacer(),
                                    if (_kind == FeedKind.following && f.loading && app.feeds.progress.$2 > 0)
                                      Text(
                                        '${app.feeds.progress.$1} of ${app.feeds.progress.$2}',
                                        style: YfType.numberSmall.copyWith(color: p.inkSoft),
                                      ),
                                  ],
                                ),
                              ),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: YfSegmented<FeedKind>(
                                values: [if (signed) FeedKind.mine, FeedKind.following, FeedKind.discover],
                                labels: [if (signed) 'Your YouTube', 'Following', 'Discover'],
                                value: _kind,
                                onChanged: _go,
                              ),
                            ),
                            if (_kind == FeedKind.following && lib.groups.isNotEmpty)
                              YfChips<String?>(
                                scroll: true,
                                value: group?.name,
                                choices: [
                                  const YfChoice(null, 'All'),
                                  for (final g in lib.groups) YfChoice(g.name, g.name),
                                ],
                                onChanged: (g) => setState(() => _group = g),
                              ),
                            if (_kind != FeedKind.following)
                              Text(
                                _kind == FeedKind.mine
                                    ? 'The feed YouTube makes for you, with your rules on top.'
                                    : 'Made on this device from what you finish. Each one says why it is here.',
                                style: YfType.caption.copyWith(color: p.inkSoft),
                              ),
                            if (go != null && group == null)
                              YfCard(
                                onTap: () => app.ctl.open(go.video),
                                progress: go.part,
                                active: false,
                                padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                                child: Row(
                                  spacing: 12,
                                  children: [
                                    SizedBox(width: 100, child: VideoThumb(go.video, radius: 14)),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        spacing: 3,
                                        children: [
                                          Text(
                                            app.rules.title(go.video),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: YfType.strong.copyWith(color: p.ink),
                                          ),
                                          Text(
                                            'Go on where you stopped',
                                            style: YfType.caption.copyWith(color: p.inkSoft),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                                      child: Icon(PhFill.play, size: 20, color: p.onAccent),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(),
                          ],
                        ),
                      ),
                      if (empty) SliverToBoxAdapter(child: _Empty(_kind)),
                      if (!empty)
                        VideoGrid(
                          count: r.show.length,
                          builder: (_, i) => VideoCard(r.show[i], why: f.why[r.show[i].id]),
                        ),
                      SliverToBoxAdapter(child: empty ? const SizedBox() : _end(context, f, r.hidden, r.show)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _end(BuildContext context, FeedList f, Map<Hidden, int> hidden, List<Video> show) {
    final p = context.yf, app = context.app;
    if (f.failure != null) return TroubleCard(f.failure!, again: () => _go(_kind, fresh: true));
    if (f.loading) return const Waiting();
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        spacing: 10,
        children: [
          if (f.next != null)
            YfQuietButton(label: 'Show ten more', icon: Ph.plus, onPage: true, onTap: () => app.feeds.more(_kind)),
          YfCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              spacing: 8,
              children: [
                const YfBadge(Ph.check),
                Text(
                  _kind == FeedKind.following ? 'That is everything new.' : 'That is enough for now.',
                  textAlign: TextAlign.center,
                  style: YfType.heading.copyWith(color: p.ink),
                ),
                Text(
                  _kind == FeedKind.following
                      ? 'The feed ends here. New videos come when your channels make them.'
                      : 'It does not go on for ever by itself. You decide if you want more.',
                  textAlign: TextAlign.center,
                  style: YfType.caption.copyWith(fontSize: 14, color: p.inkSoft),
                ),
                if (hidden.isNotEmpty)
                  TextLink('Hidden: ${Rules.say(hidden)}', onTap: () => openPage(context, const FiltersPage())),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.kind);
  final FeedKind kind;
  @override
  Widget build(BuildContext context) {
    if (kind == FeedKind.discover)
      return const YfEmpty(
        icon: Ph.sparkle,
        title: 'It needs a few videos first.',
        detail: 'Watch something to its end, and yfvp finds more like it.',
      );
    return YfEmpty(
      icon: Ph.users,
      title: 'You follow nobody yet.',
      detail: 'Search for a channel you like, or bring those you already follow.',
      action: Column(
        spacing: 8,
        children: [
          YfPrimaryButton(label: 'Bring my YouTube', icon: Ph.user, onTap: () => openPage(context, const SignInPage())),
          YfQuietButton(
            label: 'Use a file',
            icon: Ph.file,
            onPage: true,
            onTap: () => openPage(context, const BringPage()),
          ),
          YfQuietButton(
            label: 'Search',
            icon: Ph.magnifyingGlass,
            onPage: true,
            onTap: () => context.app.tab.value = 1,
          ),
        ],
      ),
    );
  }
}
