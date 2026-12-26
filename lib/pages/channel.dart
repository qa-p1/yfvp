import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../data/rules.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/linked.dart';
import '../ui/menu.dart';
import '../ui/pieces.dart';
import '../ui/sheets.dart';
import '../youtube/models.dart';
import '../youtube/youtube.dart' show ChannelTab;
import 'filters.dart';
import 'playlist.dart';
import 'watch.dart';

class ChannelPage extends StatefulWidget {
  const ChannelPage({super.key, required this.id, this.name, this.avatar, this.of});

  /// Empty when only a video of the channel is known. Then [of] tells who made it.
  final String id;
  final String? name, avatar;
  final Video? of;
  @override
  State<ChannelPage> createState() => _ChannelPageState();
}

/// What was loaded for one tab, so going back and forth does not load it again.
class _Shelf {
  final items = <Object>[];
  String? next;
  Map<String, String> sorts = const {};
  String sort = '';
  bool busy = false, asked = false;

  /// Goes up when another order is wanted. What an older question still brings is not wanted any more.
  int turn = 0;
  Failure? failure;
}

class _ChannelPageState extends State<ChannelPage> {
  late Channel _c = Channel(id: widget.id, name: widget.name ?? '', avatar: widget.avatar);
  ChannelTab _tab = ChannelTab.videos;
  final _shelves = {for (final t in ChannelTab.values) t: _Shelf()};

  final _scroll = ScrollController();

  _Shelf get _s => _shelves[_tab]!;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _run(_Shelf s, Future<void> Function(bool Function() still) f, {bool fresh = false}) async {
    if (s.busy && !fresh || !mounted) return;
    final turn = ++s.turn;
    setState(() {
      if (fresh) s.items.clear();
      s
        ..busy = true
        ..failure = null;
    });
    try {
      await f(() => turn == s.turn);
    } on Failure catch (e) {
      if (turn == s.turn) s.failure = e;
    } on Object catch (e) {
      if (turn == s.turn) s.failure = Failure('This channel does not want to load.', why: '$e');
    }
    if (turn != s.turn) return;
    s.busy = false;
    if (mounted) setState(() {});
  }

  Future<void> _load() {
    final s = _s, tab = _tab;
    s.asked = true;
    return _run(s, (still) async {
      final app = context.app;
      if (_c.id.isEmpty && widget.of != null) {
        final c = await app.faces.find(widget.of!);
        if (!mounted) return;
        setState(() => _c = c);
      }
      final r = await app.yt.channel(_c.id, tab: tab);
      _c = r.channel;
      app.faces.learn(_c.id, _c.avatar, sure: true);
      if (!still()) return;
      s
        ..sorts = r.sorts
        ..sort = r.sorts.keys.firstOrNull ?? ''
        ..next = r.page.next
        ..items.clear()
        ..items.addAll(r.page.items);
    });
  }

  Future<void> _more(String token, {bool fresh = false}) {
    final s = _s;
    return _run(s, fresh: fresh, (still) async {
      final p = await context.app.yt.more(token, of: _c);
      if (!still()) return;
      final have = {for (final v in s.items.whereType<Video>()) v.id};
      final new_ = p.items.where((i) => i is! Video || have.add(i.id)).toList();
      s
        ..items.addAll(new_)
        ..next = new_.isEmpty ? null : p.next;
    });
  }

  void _retry(_Shelf s) {
    final sort = s.sorts[s.sort];
    if (s.items.isNotEmpty && s.next != null) {
      _more(s.next!);
    } else if (s.items.isEmpty && sort != null) {
      _more(sort, fresh: true);
    } else {
      _load();
    }
  }

  void _open(ChannelTab t) {
    setState(() => _tab = t);
    if (!_s.asked) _load();
  }

  static String _sortName(String s) => switch (s) {
    'Latest' => 'Newest',
    'Popular' => 'Most watched',
    _ => s,
  };

  Future<void> _sortBy() => openSheet<void>(
    context,
    builder: (sheet) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text('Which first', style: YfType.heading.copyWith(color: sheet.yf.ink)),
        YfCard.rows([
          for (final e in _s.sorts.entries)
            YfRow(
              icon: e.key == _s.sort ? PhFill.checkCircle : Ph.circle,
              title: _sortName(e.key),
              trailing: const SizedBox(),
              onTap: () {
                Navigator.pop(sheet);
                setState(() => _s.sort = e.key);
                _more(e.value, fresh: true);
              },
            ),
        ]),
      ],
    ),
  );

  void _about() => openSheet<void>(
    context,
    builder: (sheet) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(_c.name, style: YfType.heading.copyWith(color: sheet.yf.ink)),
        LinkedText(_c.about),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, lib = app.lib;
    return Scaffold(
      body: BackdropPage(
        url: _c.banner ?? _c.avatar,
        controller: _scroll,
        child: ListenableBuilder(
          listenable: lib,
          builder: (context, _) {
            final s = _s, wide = context.yfWide;
            final r = app.rules.sift(s.items.whereType<Video>(), inChannel: true);
            // The tab "Shorts" was opened on purpose, so they are shown there.
            final videos = _tab == ChannelTab.shorts ? s.items.whereType<Video>().toList() : r.show;
            final lists = s.items.whereType<ListInfo>().toList();
            return NearEnd(
              onNear: () => s.next != null && !s.busy && s.failure == null ? _more(s.next!) : null,
              child: CustomScrollView(
                controller: _scroll,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(padding: const EdgeInsets.fromLTRB(20, 6, 20, 0), child: _top(context)),
                  ),
                  PinnedHeaderSliver(
                    child: ColoredBox(
                      color: p.bg,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: TextTabs<ChannelTab>(
                              value: _tab,
                              choices: const [
                                (ChannelTab.videos, 'Videos'),
                                (ChannelTab.shorts, 'Shorts'),
                                (ChannelTab.live, 'Live'),
                                (ChannelTab.lists, 'Playlists'),
                              ],
                              onChanged: _open,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(20, 6, 20, bottomRoom(context)),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(child: _order(context, videos)),
                        if (lists.isNotEmpty)
                          SliverList.separated(
                            itemCount: lists.length,
                            itemBuilder: (_, i) => ListCard(lists[i], inChannel: true),
                            separatorBuilder: (_, _) => const SizedBox(height: 14),
                          )
                        else if (_tab == ChannelTab.shorts && (s.items.isNotEmpty || s.busy))
                          SliverGrid.builder(
                            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 210,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                              childAspectRatio: 0.62,
                            ),
                            // Empty places stand there until they have come.
                            itemCount: s.items.isEmpty ? 6 : videos.length,
                            itemBuilder: (_, i) => s.items.isEmpty
                                ? DecoratedBox(
                                    decoration: BoxDecoration(color: p.line, borderRadius: BorderRadius.circular(16)),
                                  )
                                : ShortTile(videos[i]),
                          )
                        else if (wide)
                          VideoGrid(count: videos.length, builder: (_, i) => VideoCard(videos[i], inChannel: true))
                        else
                          SliverList.separated(
                            itemCount: videos.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 16),
                            itemBuilder: (_, i) => VideoRow(videos[i], line: factsOf(videos[i], channel: false)),
                          ),
                        SliverToBoxAdapter(
                          child: s.failure != null
                              ? TroubleCard(s.failure!, again: () => _retry(s))
                              : s.busy || !s.asked
                              ? s.items.isNotEmpty
                                    ? const Waiting()
                                    : _tab == ChannelTab.shorts
                                    ? const SizedBox()
                                    : Holes(rows: !wide, count: wide ? 2 : 5)
                              : s.items.isEmpty
                              ? YfEmpty(
                                  icon: Ph.filmStrip,
                                  title: 'Nothing here.',
                                  detail: switch (_tab) {
                                    ChannelTab.live => 'This channel was never live.',
                                    ChannelTab.shorts => 'This channel makes no Shorts.',
                                    ChannelTab.lists => 'This channel made no playlists.',
                                    ChannelTab.videos => 'This channel has no videos.',
                                  },
                                )
                              : r.hidden.isNotEmpty && _tab != ChannelTab.shorts
                              ? TextLink(
                                  'Hidden: ${Rules.say(r.hidden)}',
                                  onTap: () => openPage(context, const FiltersPage()),
                                )
                              : const SizedBox(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _top(BuildContext context) {
    final p = context.yf, lib = context.app.lib, on = lib.isFollowing(_c.id), known = _c.id.isNotEmpty;
    final facts = [
      if (_c.followers != null) many(_c.followers!, 'follower'),
      if (_c.videos != null) many(_c.videos!, 'video'),
    ].join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfTopBar(
          title: '',
          actions: [
            YfIconButton(
              icon: Ph.magnifyingGlass,
              label: 'Search in this channel',
              onTap: known ? () => openPage(context, ChannelSearch(_c)) : null,
            ),
            YfIconButton(
              icon: Ph.dotsThree,
              label: 'More for this channel',
              onTap: known ? () => showChannelMenu(context, _c) : null,
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (_c.banner != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(YfRadii.card),
            child: AspectRatio(aspectRatio: context.yfWide ? 8 : 4.6, child: Pic(_c.banner)),
          ),
          const SizedBox(height: 16),
        ],
        Row(
          spacing: 16,
          children: [
            Avatar(name: _c.name, url: _c.avatar, id: _c.id, of: widget.of, size: 76),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(
                    _c.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.headline.copyWith(fontSize: 25, color: p.ink),
                  ),
                  if (_c.handle != null) Text(_c.handle!, style: YfType.strong.copyWith(fontSize: 14, color: p.ink)),
                  if (facts.isNotEmpty) Text(facts, style: YfType.caption.copyWith(color: p.inkSoft)),
                ],
              ),
            ),
          ],
        ),
        if (_c.about.isNotEmpty)
          YfPress(
            onTap: _about,
            radius: 12,
            label: 'About this channel',
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                spacing: 6,
                children: [
                  Expanded(
                    child: Text(
                      _c.about.replaceAll(RegExp(r'\s+'), ' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.body.copyWith(color: p.inkSoft),
                    ),
                  ),
                  Text('More', style: YfType.strong.copyWith(fontSize: 14, color: p.ink)),
                ],
              ),
            ),
          ),
        const SizedBox(height: 14),
        Row(
          spacing: 8,
          children: [
            Expanded(child: FollowButton(_c, on: on, expand: true)),
            if (on)
              YfIconButton(
                icon: lib.groups.any((g) => g.channels.contains(_c.id)) ? PhFill.folder : Ph.folderPlus,
                label: 'Groups',
                size: YfSize.quiet,
                filled: true,
                color: p.surface,
                iconColor: p.ink,
                onTap: () => showGroups(context, _c.id),
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  /// What comes first, and a way to play all of it.
  Widget _order(BuildContext context, List<Video> videos) {
    final p = context.yf, s = _s;
    if (s.sorts.length < 2 && videos.length < 2) return const SizedBox(height: 8);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          if (s.sorts.length > 1)
            YfPress(
              onTap: _sortBy,
              radius: 12,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: YfSize.minTap),
                child: Row(
                  spacing: 5,
                  children: [
                    Text(_sortName(s.sort), style: YfType.strong.copyWith(color: p.ink)),
                    Icon(Ph.caretDown, size: 15, color: p.inkSoft),
                  ],
                ),
              ),
            ),
          const Spacer(),
          if (videos.length > 1)
            YfPress(
              onTap: () {
                final app = context.app;
                app.lib.queue
                  ..clear()
                  ..addAll(videos.skip(1));
                app.lib.save();
                unawaited(app.ctl.open(videos.first));
              },
              radius: 12,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: YfSize.minTap),
                child: Row(
                  spacing: 7,
                  children: [
                    Icon(PhFill.play, size: 15, color: p.ink),
                    Text('Play all', style: YfType.strong.copyWith(color: p.ink)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Looks only through the videos of one channel.
class ChannelSearch extends StatefulWidget {
  const ChannelSearch(this.c, {super.key});
  final Channel c;
  @override
  State<ChannelSearch> createState() => _ChannelSearchState();
}

class _ChannelSearchState extends State<ChannelSearch> {
  final _items = <Video>[];
  String? _next;
  String _asked = '';
  bool _busy = false;
  Failure? _failure;
  int _turn = 0;

  Future<void> _go(String q, {bool more = false}) async {
    q = q.trim();
    if (q.isEmpty || more && (_next == null || _busy)) return;
    final turn = more ? _turn : ++_turn, yt = context.app.yt;
    setState(() {
      _busy = true;
      _failure = null;
      _asked = q;
      if (!more) _items.clear();
    });
    try {
      final p = more ? await yt.more(_next!, of: widget.c) : await yt.searchIn(widget.c, q);
      if (turn != _turn) return;
      _items.addAll(p.videos);
      _next = p.videos.isEmpty ? null : p.next;
    } on Failure catch (e) {
      if (turn == _turn) _failure = e;
    } on Object catch (e) {
      if (turn == _turn) _failure = Failure('The search did not work.', why: '$e');
    }
    if (mounted && turn == _turn) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ShelfPage(
    title: widget.c.name,
    onEnd: () => _go(_asked, more: true),
    slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: YfField(
            hint: 'Search in this channel',
            icon: Ph.magnifyingGlass,
            onPage: true,
            autofocus: true,
            keyboard: TextInputType.webSearch,
            onSubmitted: _go,
          ),
        ),
      ),
      SliverList.separated(
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (_, i) => VideoRow(_items[i], line: factsOf(_items[i], channel: false)),
      ),
      SliverToBoxAdapter(
        child: _failure != null
            ? TroubleCard(_failure!, again: () => _go(_asked))
            : _busy
            ? _items.isEmpty
                  ? const Holes(rows: true, count: 5)
                  : const Waiting()
            : _asked.isNotEmpty && _items.isEmpty
            ? const YfEmpty(icon: Ph.magnifyingGlass, title: 'Nothing is called that.', detail: 'Try fewer words.')
            : const SizedBox(),
      ),
    ],
  );
}
