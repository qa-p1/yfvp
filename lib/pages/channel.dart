import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../data/rules.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/menu.dart';
import '../ui/sheets.dart';
import '../youtube/models.dart';
import '../youtube/youtube.dart' show ChannelTab;
import 'filters.dart';
import 'playlist.dart';
import 'watch.dart';

class ChannelPage extends StatefulWidget {
  const ChannelPage({super.key, required this.id, this.name, this.avatar});
  final String id;
  final String? name, avatar;
  @override
  State<ChannelPage> createState() => _ChannelPageState();
}

class _ChannelPageState extends State<ChannelPage> {
  late Channel _c = Channel(id: widget.id, name: widget.name ?? '', avatar: widget.avatar);
  ChannelTab _tab = ChannelTab.videos;
  String _sort = 'Latest';
  Map<String, String> _sorts = const {};
  final _items = <Object>[];
  String? _next;
  bool _busy = false, _about = false;
  Failure? _failure;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _run(Future<void> Function() f) async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await f();
    } on Failure catch (e) {
      _failure = e;
    } on Object catch (e) {
      _failure = Failure('This channel does not want to load.', why: '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _load() => _run(() async {
    final r = await context.app.yt.channel(widget.id, tab: _tab);
    _c = r.channel;
    _sorts = r.sorts;
    _sort = 'Latest';
    _items
      ..clear()
      ..addAll(r.page.items);
    _next = r.page.next;
  });

  Future<void> _more(String token, {bool fresh = false}) => _run(() async {
    final p = await context.app.yt.more(token, of: _c);
    if (fresh) _items.clear();
    _items.addAll(p.items);
    _next = p.next;
  });

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, lib = app.lib;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: lib,
          builder: (context, _) {
            final hiddenChannel = lib.blocked.any((c) => c.id == widget.id);
            final r = app.rules.sift(_items.whereType<Video>(), inChannel: true);
            // The tab "Shorts" was opened on purpose, so they are shown there.
            final videos = _tab == ChannelTab.shorts ? _items.whereType<Video>().toList() : r.show;
            final lists = _items.whereType<ListInfo>().toList();
            return NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.axis == Axis.vertical &&
                    n.metrics.extentAfter < 900 &&
                    _next != null &&
                    !_busy &&
                    _failure == null)
                  _more(_next!);
                return false;
              },
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(20, 6, 20, bottomRoom(context)),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 14,
                            children: [
                              const YfTopBar(title: ''),
                              Row(
                                spacing: 14,
                                children: [
                                  Avatar(name: _c.name, url: _c.avatar, size: 68),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      spacing: 3,
                                      children: [
                                        Text(_c.name, style: YfType.heading.copyWith(color: p.ink)),
                                        Text(
                                          [
                                            ?_c.handle,
                                            if (_c.followers != null) '${count(_c.followers!)} followers',
                                            if (_c.videos != null) '${_c.videos} videos',
                                          ].join(', '),
                                          style: YfType.caption.copyWith(color: p.inkSoft),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (_c.about.isNotEmpty)
                                GestureDetector(
                                  onTap: () => setState(() => _about = !_about),
                                  child: _about
                                      ? LinkedText(_c.about)
                                      : Text(
                                          _c.about.replaceAll('\n', ' '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: YfType.body.copyWith(color: p.inkSoft),
                                        ),
                                ),
                              Row(
                                spacing: 8,
                                children: [
                                  Expanded(child: FollowButton(_c, on: lib.isFollowing(widget.id), expand: true)),
                                  YfQuietButton(
                                    label: hiddenChannel ? 'Show again' : 'Never show',
                                    icon: hiddenChannel ? Ph.eye : Ph.eyeSlash,
                                    expand: false,
                                    onPage: true,
                                    onTap: () => lib.block(_c, !hiddenChannel),
                                  ),
                                ],
                              ),
                              if (lib.isFollowing(widget.id)) _Groups(widget.id),
                              YfChips<ChannelTab>(
                                scroll: true,
                                value: _tab,
                                choices: const [
                                  YfChoice(ChannelTab.videos, 'Videos'),
                                  YfChoice(ChannelTab.live, 'Live'),
                                  YfChoice(ChannelTab.shorts, 'Shorts'),
                                  YfChoice(ChannelTab.lists, 'Playlists'),
                                ],
                                onChanged: (t) {
                                  _tab = t;
                                  _items.clear();
                                  _next = null;
                                  _sorts = const {};
                                  _load();
                                },
                              ),
                              if (_sorts.isNotEmpty)
                                YfChips<String>(
                                  scroll: true,
                                  value: _sort,
                                  choices: [
                                    for (final s in _sorts.keys)
                                      YfChoice(s, switch (s) {
                                        'Latest' => 'Newest',
                                        'Popular' => 'Most watched',
                                        _ => s,
                                      }),
                                  ],
                                  onChanged: (s) {
                                    setState(() => _sort = s);
                                    _more(_sorts[s]!, fresh: true);
                                  },
                                ),
                              const SizedBox(),
                            ],
                          ),
                        ),
                        if (lists.isNotEmpty)
                          SliverList.separated(
                            itemCount: lists.length,
                            itemBuilder: (_, i) => ListCard(lists[i]),
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                          ),
                        VideoGrid(count: videos.length, builder: (_, i) => VideoCard(videos[i], inChannel: true)),
                        SliverToBoxAdapter(
                          child: _failure != null
                              ? TroubleCard(_failure!, again: _items.isEmpty ? _load : () => _more(_next!))
                              : _busy
                              ? const Waiting()
                              : _items.isEmpty
                              ? const YfEmpty(
                                  icon: Ph.filmStrip,
                                  title: 'Nothing here.',
                                  detail: 'This channel has none of these.',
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
}

/// Which of the person's groups this channel is in.
class _Groups extends StatelessWidget {
  const _Groups(this.id);
  final String id;

  @override
  Widget build(BuildContext context) {
    final lib = context.app.lib;
    final mine = lib.groups.where((g) => g.channels.contains(id)).map((g) => g.name).join(', ');
    return TextLink(
      mine.isEmpty ? 'Put in a group' : 'In: $mine',
      onTap: () => openSheet<void>(
        context,
        builder: (sheet) => ListenableBuilder(
          listenable: lib,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text('Groups', style: YfType.heading.copyWith(color: context.yf.ink)),
              Text('They stand as buttons over “Following”.', style: YfType.body.copyWith(color: context.yf.inkSoft)),
              if (lib.groups.isNotEmpty)
                YfCard.rows([
                  for (final g in lib.groups)
                    YfSwitchRow(
                      icon: Ph.folder,
                      title: g.name,
                      detail: '${g.channels.length} channels',
                      value: g.channels.contains(id),
                      onChanged: (on) {
                        on ? g.channels.add(id) : g.channels.remove(id);
                        if (g.channels.isEmpty) lib.groups.remove(g);
                        lib.save();
                      },
                    ),
                ]),
              NewGroup(id),
            ],
          ),
        ),
      ),
    );
  }
}
