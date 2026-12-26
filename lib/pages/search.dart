import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../data/rules.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/menu.dart';
import '../ui/pieces.dart';
import '../youtube/links.dart';
import '../youtube/models.dart';
import '../youtube/youtube.dart';
import 'channels.dart';
import 'playlist.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.focus});
  final FocusNode focus;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _c = TextEditingController();
  late final ValueNotifier<int> _tab = context.app.tab;
  String _asked = '';
  SearchFor _what = SearchFor.videos;
  SearchOrder _order = SearchOrder.best;
  SearchLength _length = SearchLength.any;
  SearchAge _age = SearchAge.any;
  final _items = <Object>[];
  List<String> _ideas = const [];
  String? _next;
  bool _busy = false, _all = false, _filters = false;
  Failure? _failure;
  Timer? _wait;
  int _turn = 0;
  _Topic? _topic;

  @override
  void initState() {
    super.initState();
    context.app.search.addListener(_fromOutside);
    _tab.addListener(_shown);
  }

  void _fromOutside() {
    final q = context.app.search.value;
    if (q.isEmpty) return;
    _c.text = q;
    _go(q);
  }

  @override
  void dispose() {
    _wait?.cancel();
    _tab.removeListener(_shown);
    _c.dispose();
    super.dispose();
  }

  void _typed(String t) {
    setState(() {});
    _wait?.cancel();
    if (t.trim().isEmpty) {
      _turn++;
      setState(() {
        _ideas = const [];
        _asked = '';
        _items.clear();
        _busy = false;
      });
      return;
    }
    final turn = _turn;
    _wait = Timer(const Duration(milliseconds: 220), () async {
      try {
        final l = await context.app.yt.suggest(t.trim());
        // Who has searched already wants the answers, not more ideas.
        if (mounted && _c.text == t && turn == _turn) setState(() => _ideas = l);
      } on Failure {
        // Search works without ideas.
      }
    });
  }

  void _use(String q) {
    _c.text = q;
    _go(q);
  }

  /// Something lies in the clipboard. What it is, the phone only tells after the person said yes.
  bool _link = false;
  Future<void> _clipboard() async {
    bool has;
    try {
      has = await Clipboard.hasStrings();
    } on Object {
      has = false;
    }
    if (mounted && has != _link) setState(() => _link = has);
  }

  Future<void> _paste() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim().split('\n').first ?? '';
    if (t.isNotEmpty && mounted) _use(t.length > 200 ? t.substring(0, 200) : t);
  }

  void _shown() {
    if (context.app.tab.value == 1) unawaited(_clipboard());
  }

  Future<void> _go(String q, {_Topic? topic}) async {
    q = q.trim();
    if (q.isEmpty) return;
    _wait?.cancel();
    widget.focus.unfocus();
    final app = context.app, turn = ++_turn;
    setState(() {
      _asked = q;
      _topic = topic;
      _ideas = const [];
      _items.clear();
      _next = null;
      _all = false;
      _busy = true;
      _failure = null;
    });
    try {
      final g = topic == null ? await app.yt.goal(q) : null;
      if (g != null) {
        if (!mounted) return;
        setState(() => _busy = false);
        switch (g) {
          case ToVideo():
            unawaited(
              app.ctl.open(
                Video(id: g.id, title: ''),
                at: g.at > 0 ? g.at : null,
              ),
            );
          case ToChannel():
            openChannel(context, g.id);
          case ToList():
            openPage(context, PlaylistPage.youtube(g.id, ''));
          case ToName():
            break;
        }
        return;
      }
      if (topic == null) app.lib.searched(q);
      final p = topic == null
          ? await app.yt.search(q, what: _what, order: _order, length: _length, age: _age)
          : await app.yt.search(q, age: topic.age, live: topic.live);
      if (turn != _turn) return;
      _items.addAll(p.items);
      _next = p.next;
    } on Failure catch (e) {
      if (turn == _turn) _failure = e;
    } on Object catch (e) {
      if (turn == _turn) _failure = Failure('The search did not work.', why: '$e');
    }
    if (mounted && turn == _turn) setState(() => _busy = false);
  }

  Future<void> _more() async {
    final t = _next;
    if (t == null || _busy) return;
    final turn = _turn;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final p = await context.app.yt.searchMore(t);
      if (turn != _turn) return;
      final have = {for (final v in _items.whereType<Video>()) v.id};
      _items.addAll(p.items.where((i) => i is! Video || have.add(i.id)));
      _next = p.items.isEmpty ? null : p.next;
    } on Failure catch (e) {
      if (turn == _turn) _failure = e;
    } on Object catch (e) {
      if (turn == _turn) _failure = Failure('The search did not work.', why: '$e');
    }
    if (mounted && turn == _turn) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, p = context.yf, lib = app.lib;
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
            child: YfField(
              controller: _c,
              focusNode: widget.focus,
              hint: 'Search, or paste a link',
              icon: Ph.magnifyingGlass,
              onPage: true,
              keyboard: TextInputType.webSearch,
              onChanged: _typed,
              onSubmitted: _go,
              trailing: _c.text.isEmpty
                  ? null
                  : YfIconButton(
                      icon: Ph.x,
                      label: 'Clear',
                      onTap: () {
                        _c.clear();
                        _typed('');
                        widget.focus.requestFocus();
                      },
                    ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: lib,
              builder: (context, _) {
                if (_ideas.isNotEmpty || _asked.isEmpty) return _before(context);
                final r = app.rules.sift(_items.whereType<Video>());
                final videos = _all ? _items.whereType<Video>().toList() : r.show;
                final others = _items.where((i) => i is! Video).toList();
                return NearEnd(
                  onNear: () => _next != null && _failure == null ? _more() : null,
                  child: CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: _choices(context)),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(20, 14, 20, bottomRoom(context)),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            if (r.hidden.isNotEmpty)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 14),
                                  child: YfCard(
                                    onTap: () => setState(() => _all = !_all),
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            'Hidden: ${Rules.say(r.hidden)}',
                                            style: YfType.caption.copyWith(color: p.inkSoft),
                                          ),
                                        ),
                                        Text(
                                          _all ? 'Hide' : 'Show',
                                          style: YfType.strong.copyWith(color: p.accentText),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            if (others.isNotEmpty)
                              SliverList.separated(
                                itemCount: others.length,
                                separatorBuilder: (_, _) => const SizedBox(height: 10),
                                itemBuilder: (_, i) => switch (others[i]) {
                                  final Channel c => ChannelRow(c),
                                  final ListInfo l => ListCard(l),
                                  _ => const SizedBox(),
                                },
                              ),
                            VideoGrid(count: videos.length, builder: (_, i) => VideoCard(videos[i])),
                            SliverToBoxAdapter(
                              child: _failure != null
                                  ? TroubleCard(
                                      _failure!,
                                      again: _items.isEmpty ? () => _go(_asked, topic: _topic) : _more,
                                    )
                                  : _busy
                                  ? _items.isEmpty
                                        ? const Holes()
                                        : const Waiting()
                                  : _items.isEmpty
                                  ? const YfEmpty(
                                      icon: Ph.magnifyingGlass,
                                      title: 'Nothing is called that.',
                                      detail: 'Try fewer words, or another length.',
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
        ],
      ),
    );
  }

  /// They stay as they are when somebody searches for the next thing.
  Widget _choices(BuildContext context) {
    void set(void Function() f) {
      f();
      _go(_asked);
    }

    Widget row(Widget w) => SizedBox(height: YfSize.chip, child: w);
    final chosen = _length != SearchLength.any || _age != SearchAge.any || _order != SearchOrder.best;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          children: [
            Expanded(
              child: row(
                YfScrollChips<SearchFor>(
                  value: _what,
                  choices: const [
                    YfChoice(SearchFor.videos, 'Videos'),
                    YfChoice(SearchFor.channels, 'Channels'),
                    YfChoice(SearchFor.lists, 'Playlists'),
                  ],
                  onChanged: (v) => set(() => _what = v),
                ),
              ),
            ),
            if (_what == SearchFor.videos)
              Padding(
                padding: const EdgeInsets.only(right: 20),
                child: YfIconButton(
                  icon: chosen ? PhFill.slidersHorizontal : Ph.slidersHorizontal,
                  label: 'Length, age and order',
                  iconColor: chosen || _filters ? context.yf.accentText : null,
                  onTap: () => setState(() => _filters = !_filters),
                ),
              ),
          ],
        ),
        if (_what == SearchFor.videos && (_filters || chosen)) ...[
          row(
            YfScrollChips<SearchLength>(
              value: _length,
              choices: const [
                YfChoice(SearchLength.any, 'Any length'),
                YfChoice(SearchLength.short, 'Under 4 min'),
                YfChoice(SearchLength.medium, '4 to 20 min'),
                YfChoice(SearchLength.long, 'Over 20 min'),
              ],
              onChanged: (v) => set(() => _length = v),
            ),
          ),
          row(
            YfScrollChips<Object>(
              value: _order == SearchOrder.best ? _age : _order,
              choices: const [
                YfChoice(SearchAge.any, 'Best match'),
                YfChoice(SearchOrder.newest, 'Newest'),
                YfChoice(SearchOrder.views, 'Most watched'),
                YfChoice(SearchAge.today, 'Today'),
                YfChoice(SearchAge.week, 'This week'),
                YfChoice(SearchAge.month, 'This month'),
                YfChoice(SearchAge.year, 'This year'),
              ],
              onChanged: (v) => set(() {
                _order = v is SearchOrder ? v : SearchOrder.best;
                _age = v is SearchAge ? v : SearchAge.any;
              }),
            ),
          ),
        ],
      ],
    );
  }

  /// Before anything is typed, and while it is.
  Widget _before(BuildContext context) {
    final p = context.yf, app = context.app, lib = app.lib;
    if (_ideas.isNotEmpty) {
      return ListView(
        padding: EdgeInsets.fromLTRB(20, 0, 8, bottomRoom(context)),
        children: [
          for (final q in _ideas)
            _Line(
              q,
              typed: _c.text.trim().toLowerCase(),
              icon: lib.searches.contains(q) ? Ph.clockCounterClockwise : Ph.magnifyingGlass,
              onTap: () => _use(q),
              end: Ph.arrowUpLeft,
              endLabel: 'Write it in',
              onEnd: () {
                _c.text = '$q ';
                _c.selection = TextSelection.collapsed(offset: _c.text.length);
                _typed(_c.text);
                widget.focus.requestFocus();
              },
            ),
        ],
      );
    }
    return ListenableBuilder(
      listenable: app.feeds,
      builder: (context, _) => ToTop(
        tab: 1,
        onTop: widget.focus.requestFocus,
        builder: (c) => ListView(
          controller: c,
          padding: EdgeInsets.only(bottom: bottomRoom(context)),
          children: [
            if (_link)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: YfPress(
                  onTap: _paste,
                  radius: 18,
                  color: p.surface,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                    child: Row(
                      spacing: 12,
                      children: [
                        Icon(Ph.link, size: 20, color: p.ink),
                        Expanded(
                          child: Text('Open what I copied', style: YfType.strong.copyWith(color: p.ink)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (lib.searches.isNotEmpty) ...[
              Head(
                'Recent',
                inset: 20,
                trailing: TextLink(
                  'Clear',
                  onTap: () {
                    final old = [...lib.searches];
                    lib.searches.clear();
                    lib.save();
                    app.ctl.say(
                      'Forgotten.',
                      action: 'Undo',
                      run: () {
                        lib.searches.addAll(old);
                        lib.save();
                      },
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
                child: Column(
                  children: [
                    for (final q in lib.searches.take(5))
                      _Line(
                        q,
                        icon: Ph.clockCounterClockwise,
                        onTap: () => _use(q),
                        end: Ph.x,
                        endLabel: 'Forget it',
                        onEnd: () {
                          lib.searches.remove(q);
                          lib.save();
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (lib.follows.isNotEmpty) ...[
              Head('Your channels', inset: 20, onTap: () => openPage(context, const AllChannelsPage())),
              const SizedBox(height: 4),
              Builder(
                builder: (context) {
                  final now = channelsNow(context);
                  return FaceRail(now.order.take(24).toList(), fresh: now.fresh);
                },
              ),
              const SizedBox(height: 14),
            ],
            const Head('Look around', inset: 20),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: LayoutBuilder(
                builder: (context, c) {
                  final n = c.maxWidth < 520 ? 2 : 4, w = (c.maxWidth - 10 * (n - 1)) / n;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final t in _topics)
                        SizedBox(
                          width: w,
                          child: YfPress(
                            onTap: () {
                              _c.text = t.name;
                              _go(t.ask, topic: t);
                            },
                            radius: 18,
                            color: p.surface,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 16, 12, 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 18,
                                children: [
                                  Icon(t.icon, size: 24, color: p.ink),
                                  Text(t.name, style: YfType.strong.copyWith(color: p.ink)),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Something to look at without knowing its name.
typedef _Topic = ({String name, String ask, IconData icon, SearchAge age, bool live});
const List<_Topic> _topics = [
  (name: 'Live now', ask: 'live', icon: Ph.broadcast, age: SearchAge.any, live: true),
  (name: 'Music', ask: 'music video', icon: Ph.musicNotes, age: SearchAge.month, live: false),
  (name: 'Gaming', ask: 'gaming', icon: Ph.gameController, age: SearchAge.week, live: false),
  (name: 'Podcasts', ask: 'podcast full episode', icon: Ph.microphone, age: SearchAge.week, live: false),
  (name: 'News', ask: 'news', icon: Ph.newspaper, age: SearchAge.today, live: false),
  (name: 'Learning', ask: 'explained', icon: Ph.graduationCap, age: SearchAge.month, live: false),
  (name: 'Sport', ask: 'highlights', icon: Ph.soccerBall, age: SearchAge.week, live: false),
  (name: 'Film trailers', ask: 'official trailer', icon: Ph.filmSlate, age: SearchAge.month, live: false),
];

/// One thing to search for. What was typed already is quieter than the rest.
class _Line extends StatelessWidget {
  const _Line(
    this.q, {
    required this.icon,
    required this.onTap,
    required this.end,
    required this.endLabel,
    required this.onEnd,
    this.typed = '',
  });
  final String q, typed, endLabel;
  final IconData icon, end;
  final VoidCallback onTap, onEnd;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, n = typed.isNotEmpty && q.toLowerCase().startsWith(typed) ? typed.length : 0;
    return Row(
      children: [
        Expanded(
          child: YfPress(
            onTap: onTap,
            radius: 12,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                spacing: 14,
                children: [
                  Icon(icon, size: 20, color: p.inkSoft),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          if (n > 0)
                            TextSpan(
                              text: q.substring(0, n),
                              style: TextStyle(color: p.inkSoft),
                            ),
                          TextSpan(text: q.substring(n)),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.strong.copyWith(color: p.ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        YfIconButton(icon: end, label: endLabel, iconColor: p.inkSoft, onTap: onEnd),
      ],
    );
  }
}

/// Chips on one line that go to the edge of the screen.
class YfScrollChips<T> extends StatelessWidget {
  const YfScrollChips({super.key, required this.choices, required this.value, required this.onChanged});
  final List<YfChoice<T>> choices;
  final T value;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: YfChips<T>(choices: choices, value: value, onChanged: onChanged),
  );
}
