import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../data/rules.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/menu.dart';
import '../youtube/links.dart';
import '../youtube/models.dart';
import '../youtube/youtube.dart';
import 'playlist.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.focus});
  final FocusNode focus;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _c = TextEditingController();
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

  @override
  void initState() {
    super.initState();
    context.app.search.addListener(_fromOutside);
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
    _c.dispose();
    super.dispose();
  }

  void _typed(String t) {
    setState(() {});
    _wait?.cancel();
    if (t.trim().isEmpty) {
      setState(() {
        _ideas = const [];
        _asked = '';
        _items.clear();
      });
      return;
    }
    _wait = Timer(const Duration(milliseconds: 220), () async {
      try {
        final l = await context.app.yt.suggest(t.trim());
        if (mounted && _c.text == t) setState(() => _ideas = l);
      } on Failure {
        // Search works without ideas.
      }
    });
  }

  Future<void> _go(String q) async {
    q = q.trim();
    if (q.isEmpty) return;
    _wait?.cancel();
    widget.focus.unfocus();
    final app = context.app, turn = ++_turn;
    setState(() {
      _asked = q;
      _ideas = const [];
      _items.clear();
      _next = null;
      _all = false;
      _busy = true;
      _failure = null;
    });
    try {
      final g = await app.yt.goal(q);
      if (g != null) {
        if (!mounted) return;
        setState(() => _busy = false);
        switch (g) {
          case ToVideo():
            unawaited(
              app.ctl.open(
                Video(id: g.id, title: 'Video'),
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
      app.lib.searched(q);
      final p = await app.yt.search(q, what: _what, order: _order, length: _length, age: _age);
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
    setState(() => _busy = true);
    try {
      final p = await context.app.yt.searchMore(t);
      if (turn != _turn) return;
      _items.addAll(p.items);
      _next = p.items.isEmpty ? null : p.next;
    } on Failure catch (e) {
      _failure = e;
    } on Object catch (e) {
      _failure = Failure('The search did not work.', why: '$e');
    }
    if (mounted) setState(() => _busy = false);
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
                return NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.axis == Axis.vertical &&
                        n.metrics.extentAfter < 900 &&
                        _next != null &&
                        _failure == null)
                      _more();
                    return false;
                  },
                  child: CustomScrollView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                                  ? TroubleCard(_failure!, again: () => _go(_asked))
                                  : _busy
                                  ? const Waiting()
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

  Widget _before(BuildContext context) {
    final p = context.yf, lib = context.app.lib;
    final l = _ideas.isNotEmpty ? _ideas : lib.searches;
    return ListView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, bottomRoom(context)),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (_ideas.isEmpty && l.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: YfSection(
              'You searched for',
              trailing: TextLink(
                'Clear',
                onTap: () {
                  lib.searches.clear();
                  lib.save();
                },
              ),
            ),
          ),
        if (l.isNotEmpty)
          YfCard(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Column(
              children: [
                for (final q in l.take(12))
                  Row(
                    children: [
                      Expanded(
                        child: YfPress(
                          onTap: () {
                            _c.text = q;
                            _go(q);
                          },
                          radius: 14,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                            child: Row(
                              spacing: 12,
                              children: [
                                Icon(
                                  _ideas.isEmpty ? Ph.clockCounterClockwise : Ph.magnifyingGlass,
                                  size: 20,
                                  color: p.inkSoft,
                                ),
                                Expanded(
                                  child: Text(
                                    q,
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
                      YfIconButton(
                        icon: _ideas.isEmpty ? Ph.x : Ph.arrowUpLeft,
                        label: _ideas.isEmpty ? 'Forget it' : 'Write it in',
                        onTap: () {
                          if (_ideas.isEmpty) {
                            lib.searches.remove(q);
                            lib.save();
                          } else {
                            _c.text = '$q ';
                            _typed(_c.text);
                            widget.focus.requestFocus();
                          }
                        },
                      ),
                    ],
                  ),
              ],
            ),
          ),
        if (_ideas.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              l.isEmpty
                  ? 'Nothing trending here, and nobody’s idea of what you should watch. Type something, or paste a link.'
                  : 'Nothing trending here. Only what you looked for, and only on this device.',
              textAlign: l.isEmpty ? TextAlign.center : TextAlign.start,
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
          ),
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

class ChannelRow extends StatelessWidget {
  const ChannelRow(this.c, {super.key});
  final Channel c;
  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfCard(
      onTap: () => openChannel(context, c.id, name: c.name, avatar: c.avatar),
      padding: const EdgeInsets.all(12),
      child: Row(
        spacing: 12,
        children: [
          Avatar(name: c.name, url: c.avatar, size: 52),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.strong.copyWith(color: p.ink),
                ),
                Text(
                  [?c.handle, if (c.followers != null) '${count(c.followers!)} followers'].join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.caption.copyWith(color: p.inkSoft),
                ),
              ],
            ),
          ),
          Icon(Ph.caretRight, size: 17, color: p.inkFaint),
        ],
      ),
    );
  }
}
