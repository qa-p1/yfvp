import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../data/rules.dart';
import '../player/ctl.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/brand.dart';
import '../ui/download.dart';
import '../ui/linked.dart';
import '../ui/menu.dart';
import '../ui/talk.dart';
import '../ui/words.dart';
import '../youtube/extras.dart' show PartKind;
import '../youtube/models.dart';

/// Everything below or beside the video.
class WatchBody extends StatefulWidget {
  const WatchBody({super.key, this.only});

  /// On a computer the facts stand under the video and the rest beside it.
  final bool? only;
  @override
  State<WatchBody> createState() => _WatchBodyState();
}

class _WatchBodyState extends State<WatchBody> {
  String? _of;
  final _scroll = ScrollController(), _follow = Following(), _tabs = GlobalKey();
  late final Ctl _ctl = context.app.ctl;

  @override
  void initState() {
    super.initState();
    _ctl.look.addListener(_look);
  }

  @override
  void dispose() {
    _ctl.look.removeListener(_look);
    _scroll.dispose();
    super.dispose();
  }

  /// Somebody wants to see what stands below the video, so it comes up.
  void _look() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final c = _tabs.currentContext;
    if (c == null || !c.mounted) return;
    unawaited(Scrollable.ensureVisible(c, duration: context.yfCalm ? Duration.zero : YfMotion.standard));
  });

  @override
  Widget build(BuildContext context) {
    final app = context.app, ctl = app.ctl;
    return ListenableBuilder(
      listenable: Listenable.merge([ctl, app.lib]),
      builder: (context, _) {
        final v = ctl.video;
        if (v == null) return const SizedBox();
        if (_of != v.id) {
          _of = v.id;
          if (_scroll.hasClients)
            WidgetsBinding.instance.addPostFrameCallback((_) => _scroll.hasClients ? _scroll.jumpTo(0) : null);
        }
        final tab = ctl.tab ?? (v.mine ? (ctl.lines.isEmpty ? Beside.next : Beside.words) : Beside.comments);
        final pad = EdgeInsets.fromLTRB(20, 14, 20, 40 + MediaQuery.paddingOf(context).bottom);
        final facts = Facts(v);
        final tabs = _Tabs(key: _tabs, value: tab, onChanged: (t) => setState(() => ctl.tab = t));
        final slivers = [
          if (widget.only != false) SliverToBoxAdapter(child: facts),
          if (widget.only == null) const SliverToBoxAdapter(child: SizedBox(height: 14)),
          if (widget.only != true) ...[
            SliverToBoxAdapter(child: tabs),
            const SliverToBoxAdapter(child: SizedBox(height: 14)),
            switch (tab) {
              Beside.words => WordsList(key: ValueKey('w${v.id}'), scroll: _scroll, follow: _follow),
              Beside.parts => const PartsList(),
              Beside.next => const NextList(),
              Beside.comments || Beside.about => TalkList(v),
            },
          ],
        ];
        return Stack(
          fit: StackFit.expand,
          children: [
            CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverPadding(
                  padding: widget.only == null ? pad : EdgeInsets.fromLTRB(14, 14, 14, pad.bottom),
                  sliver: SliverMainAxisGroup(slivers: slivers),
                ),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 16 + MediaQuery.paddingOf(context).bottom,
              child: Center(child: BackToNow(_follow)),
            ),
          ],
        );
      },
    );
  }
}

/// What can be opened beside the video on the whole screen. The video stays, only smaller.
class BesidePanel extends StatefulWidget {
  const BesidePanel(this.what, {super.key});
  final Beside what;
  @override
  State<BesidePanel> createState() => _BesidePanelState();
}

class _BesidePanelState extends State<BesidePanel> {
  // One for each, so that every list keeps its own place.
  final _scrolls = {for (final b in Beside.values) b: ScrollController()};
  final _follow = Following(), _names = ScrollController();
  static const _order = [Beside.parts, Beside.next, Beside.comments, Beside.words, Beside.about];

  @override
  void initState() {
    super.initState();
    _show(jump: true);
  }

  @override
  void didUpdateWidget(BesidePanel old) {
    super.didUpdateWidget(old);
    if (old.what != widget.what) _show();
  }

  /// There is not always room for all names. The chosen one is always seen.
  void _show({bool jump = false}) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_names.hasClients) return;
    final to = _names.position.maxScrollExtent * _order.indexOf(widget.what) / (_order.length - 1);
    if (jump || context.yfCalm) return _names.jumpTo(to);
    unawaited(_names.animateTo(to, duration: YfMotion.standard, curve: YfMotion.curve));
  });

  @override
  void dispose() {
    for (final s in _scrolls.values) {
      s.dispose();
    }
    _names.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, ctl = app.ctl, p = context.yf;
    return ListenableBuilder(
      listenable: Listenable.merge([ctl, app.lib]),
      builder: (context, _) {
        final v = ctl.video;
        if (v == null) return const SizedBox();
        final what = widget.what, scroll = _scrolls[what]!;
        return ColoredBox(
          color: p.bg,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _names,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.only(left: 14, right: 6),
                        child: YfChips<Beside>(
                          value: what,
                          choices: [
                            if (!v.mine) const YfChoice(Beside.parts, 'Parts'),
                            const YfChoice(Beside.next, 'Next'),
                            if (!v.mine) const YfChoice(Beside.comments, 'Comments'),
                            const YfChoice(Beside.words, 'Words'),
                            if (!v.mine) const YfChoice(Beside.about, 'About'),
                          ],
                          onChanged: ctl.lookAt,
                        ),
                      ),
                    ),
                    YfIconButton(icon: Ph.x, label: 'Close', onTap: ctl.closeBeside),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomScrollView(
                      key: ValueKey((v.id, what)),
                      controller: scroll,
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            14,
                            8,
                            14,
                            24 + MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom,
                          ),
                          sliver: switch (what) {
                            Beside.words => WordsList(scroll: scroll, follow: _follow, alone: true),
                            Beside.parts => PartsList(scroll: scroll),
                            Beside.next => const NextList(width: 116),
                            Beside.comments => TalkList(v),
                            Beside.about => SliverToBoxAdapter(child: Facts(v, open: true)),
                          },
                        ),
                      ],
                    ),
                    Positioned(left: 0, right: 0, bottom: 16, child: Center(child: BackToNow(_follow))),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// What a video is called, what the channel wrote, and everything that can be done with it.
class Facts extends StatefulWidget {
  const Facts(this.v, {super.key, this.open = false});
  final Video v;

  /// With the whole description from the start.
  final bool open;
  @override
  State<Facts> createState() => _FactsState();
}

class _FactsState extends State<Facts> {
  late bool _more = widget.open;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, ctl = app.ctl, lib = app.lib, v = widget.v, a = ctl.about;
    final title = app.rules.title(v), loud = title != v.title;
    final text = ctl.text;
    final on = lib.isFollowing(v.channelId);
    final facts = [
      if (v.views != null) v.live ? '${count(v.views!)} watching' : views(v.views!),
      if (v.at != null) ago(v.at!),
    ].join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: text.isEmpty ? null : () => setState(() => _more = !_more),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(title, style: YfType.heading.copyWith(color: p.ink)),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: facts),
                    if (loud) TextSpan(text: '${facts.isEmpty ? '' : '. '}Uploaded as “${v.title}”'),
                    if (text.isNotEmpty)
                      TextSpan(
                        text: _more ? '  Less' : '  More',
                        style: TextStyle(color: p.accentText, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
                style: YfType.caption.copyWith(color: p.inkSoft),
              ),
            ],
          ),
        ),
        if (_more && text.isNotEmpty) YfCard(child: LinkedText(text)),
        if (a?.ai ?? false)
          const Align(
            alignment: Alignment.centerLeft,
            child: YfPill('YouTube says: made or changed with AI', icon: Ph.robot),
          ),
        if (!v.mine)
          Row(
            children: [
              Expanded(
                child: YfPress(
                  radius: 16,
                  onTap: () => openChannelOf(context, v),
                  child: Row(
                    spacing: 10,
                    children: [
                      Avatar(name: v.channel, url: v.avatar, id: v.channelId, size: 42),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              v.channel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: YfType.strong.copyWith(color: p.ink),
                            ),
                            if (a?.followers != null)
                              Text(many(a!.followers!, 'follower'), style: YfType.caption.copyWith(color: p.inkSoft)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FollowButton(
                Channel(id: v.channelId ?? '', name: v.channel, avatar: v.avatar),
                on: on,
              ),
            ],
          ),
        if (!v.mine) _VoteRow(v),
        _Actions(v),
        if (lib.queue.isNotEmpty)
          YfCard(
            onTap: ctl.next,
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              spacing: 12,
              children: [
                SizedBox(width: 78, child: VideoThumb(lib.queue.first, radius: 11)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Next: ${app.rules.title(lib.queue.first)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.strong.copyWith(color: p.ink),
                      ),
                      Text('${lib.queue.length} in the queue', style: YfType.caption.copyWith(color: p.inkSoft)),
                    ],
                  ),
                ),
                YfIconButton(icon: PhFill.skipForward, label: 'Play it now', onTap: ctl.next),
              ],
            ),
          ),
      ],
    );
  }
}

class FollowButton extends StatelessWidget {
  const FollowButton(this.c, {super.key, required this.on, this.expand = false});
  final Channel c;
  final bool on, expand;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app;
    final label = Text(on ? 'Following' : 'Follow', style: YfType.strong.copyWith(color: on ? p.ink : p.onAccent));
    return YfPress(
      radius: 16,
      haptic: true,
      color: on ? p.surface : p.accent,
      onTap: c.id.isEmpty ? null : () => followChannel(app, c, !on),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: expand ? YfSize.quiet : YfSize.minTap),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 8,
            children: [
              if (expand) Icon(on ? Ph.check : Ph.plus, size: 20, color: on ? p.ink : p.onAccent),
              label,
            ],
          ),
        ),
      ),
    );
  }
}

class _VoteRow extends StatelessWidget {
  const _VoteRow(this.v);
  final Video v;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, ctl = app.ctl, lib = app.lib;
    final mine = lib.votes[v.id] ?? 0, x = ctl.votes, likes = x?.likes ?? ctl.about?.likes;
    void vote(int to) {
      final n = mine == to ? 0 : to;
      n == 0 ? lib.votes.remove(v.id) : lib.votes[v.id] = n;
      lib.save();
      if (app.account.signedIn && lib.settings.actAsMe && !v.mine)
        unawaited(app.account.vote(v.id, n).catchError((Object e) => ctl.say('YouTube was not told: $e')));
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: p.surface,
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: _Side(
                  icon: mine == 1 ? PhFill.thumbsUp : Ph.thumbsUp,
                  text: likes == null ? null : count(likes + (mine == 1 ? 1 : 0)),
                  label: 'Like',
                  on: mine == 1,
                  onTap: () => vote(1),
                ),
              ),
              const _Line(),
              Expanded(
                flex: 4,
                child: _Side(
                  icon: mine == -1 ? PhFill.thumbsDown : Ph.thumbsDown,
                  text: x?.dislikes == null ? null : count(x!.dislikes + (mine == -1 ? 1 : 0)),
                  label: 'Dislike',
                  on: mine == -1,
                  onTap: () => vote(-1),
                ),
              ),
              if (!v.live) ...[const _Line(), Expanded(flex: 5, child: _Fetch(v))],
            ],
          ),
        ),
      ),
    );
  }
}

/// The thin line between things that do not belong together.
class _Line extends StatelessWidget {
  const _Line();
  @override
  Widget build(BuildContext context) =>
      Container(width: 1.2, height: 22, color: context.yf.inkFaint.withValues(alpha: 0.55));
}

class _Side extends StatelessWidget {
  const _Side({required this.icon, required this.label, required this.onTap, this.text, this.on = false, this.part});
  final IconData icon;
  final String label;
  final String? text;
  final bool on;
  final VoidCallback onTap;
  final double? part;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfPress(
      onTap: onTap,
      label: label,
      haptic: true,
      radius: 0,
      selected: on,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (part != null)
                  SizedBox.square(
                    dimension: 19,
                    child: CircularProgressIndicator(
                      value: part == 0 ? null : part,
                      strokeWidth: 3,
                      color: p.accent,
                      backgroundColor: p.line,
                    ),
                  )
                else
                  Icon(icon, size: 21, color: p.ink),
                if (text != null) Text(text!, style: YfType.strong.copyWith(color: p.ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Fetch extends StatelessWidget {
  const _Fetch(this.v);
  final Video v;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return ListenableBuilder(
      listenable: app.saver,
      builder: (context, _) {
        final s = app.lib.saved[v.id], part = app.saver.part[v.id];
        return _Side(
          icon: s == null
              ? Ph.downloadSimple
              : s.done
              ? PhFill.checkCircle
              : Ph.warningCircle,
          text: s == null
              ? 'Download'
              : s.done
              ? 'On device'
              : part != null
              ? '${(part * 100).round()}%'
              : 'Stopped',
          label: 'Download',
          part: part,
          onTap: () => showDownload(context, v),
        );
      },
    );
  }
}

/// Comments and words stand apart, each behind a thin line. What comes next and the parts belong together.
class _Tabs extends StatelessWidget {
  const _Tabs({super.key, required this.value, required this.onChanged});
  final Beside value;
  final ValueChanged<Beside> onChanged;
  static const _names = {
    Beside.comments: 'Comments',
    Beside.next: 'Next',
    Beside.parts: 'Parts',
    Beside.words: 'Words',
  };

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Container(
      height: 52,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.raised, borderRadius: BorderRadius.circular(YfRadii.quiet)),
      child: LayoutBuilder(
        builder: (context, c) {
          const gap = 11.0, flex = [1.35, 1.0, 1.0, 1.0];
          final one = (c.maxWidth - gap * 2) / 4.35, w = [for (final f in flex) f * one];
          final x = [0.0, w[0] + gap, w[0] + gap + w[1], w[0] + gap * 2 + w[1] + w[2]];
          return Stack(
            children: [
              AnimatedPositioned(
                duration: context.yfCalm ? Duration.zero : YfMotion.standard,
                curve: YfMotion.spring,
                left: x[value.index],
                width: w[value.index],
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.isDark ? p.line : p.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              for (final at in [x[1] - gap / 2, x[3] - gap / 2])
                Positioned(left: at - 0.6, top: 11, bottom: 11, child: const _Line()),
              for (final b in _names.keys)
                Positioned(
                  left: x[b.index],
                  width: w[b.index],
                  top: 0,
                  bottom: 0,
                  child: YfPress(
                    radius: 12,
                    selected: b == value,
                    onTap: () => onChanged(b),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _names[b]!,
                          style: YfType.strong.copyWith(fontSize: 14, color: b == value ? p.ink : p.inkSoft),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions(this.v);
  final Video v;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, ctl = app.ctl, lib = app.lib;
    Widget b(IconData i, String t, VoidCallback f, {bool on = false}) => Expanded(
      child: YfPress(
        onTap: f,
        radius: 18,
        color: on ? p.accentSoft : p.surface,
        child: SizedBox(
          height: 70,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 6,
            children: [
              Icon(i, size: 21, color: on ? p.accentText : p.ink),
              Text(
                t,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: YfType.small.weight(600).copyWith(color: on ? p.accentText : p.ink),
              ),
            ],
          ),
        ),
      ),
    );
    return Row(
      spacing: 8,
      children: [
        b(
          lib.isLater(v.id) ? PhFill.clock : Ph.clock,
          lib.isLater(v.id) ? 'Saved' : 'Later',
          () => lib.setLater(v, !lib.isLater(v.id)),
          on: lib.isLater(v.id),
        ),
        b(Ph.headphones, 'Listen only', () => ctl.setListening(!ctl.listening), on: ctl.listening),
        b(Ph.playlist, 'Playlist', () => showPlaylists(context, v)),
        if (!v.mine) b(Ph.shareNetwork, 'Share', () => shareVideo(context, v, at: ctl.at > 5 ? ctl.at : 0)),
      ],
    );
  }
}

/// The chapters with their pictures, and what people marked. The one that plays is marked, and a tap jumps.
class PartsList extends StatefulWidget {
  const PartsList({super.key, this.scroll});

  /// Of a list that has nothing above it. Then it opens at the chapter that plays.
  final ScrollController? scroll;
  @override
  State<PartsList> createState() => _PartsListState();
}

class _PartsListState extends State<PartsList> {
  @override
  void initState() {
    super.initState();
    if (widget.scroll == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = widget.scroll!, ctl = context.app.ctl, n = _rows(ctl).length;
      if (!mounted || !c.hasClients || n == 0) return;
      final p = c.position, i = _rows(ctl).lastIndexWhere((r) => r.kind == null && r.at <= ctl.at + 0.05);
      // They are all about as high.
      if (i > 0) p.jumpTo(((p.maxScrollExtent + p.viewportDimension) * i / n - 60).clamp(0, p.maxScrollExtent));
    });
  }

  static List<({double at, String title, double long, PartKind? kind})> _rows(Ctl ctl) {
    final c = ctl.chapters;
    return [
      for (final (i, x) in c.indexed)
        (
          at: x.start,
          title: x.title,
          long: (i + 1 < c.length ? c[i + 1].start : max(ctl.length, x.start)) - x.start,
          kind: null,
        ),
      for (final x in ctl.parts) (at: x.start, title: x.kind.title, long: x.end - x.start, kind: x.kind),
    ]..sort((a, b) => a.at.compareTo(b.at));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: context.app.ctl, builder: (c, _) => _all(c));

  Widget _all(BuildContext context) {
    final p = context.yf, ctl = context.app.ctl, rows = _rows(ctl), board = ctl.stream?.storyboard;
    final h = ctl.about?.heat ?? const <double>[];
    var top = 0;
    // The very start is always watched most. That says nothing.
    for (var i = 4; i < h.length; i++) {
      if (top == 0 || h[i] > h[top]) top = i;
    }
    if (rows.isEmpty && h.isEmpty) {
      return SliverToBoxAdapter(
        child: ctl.about == null && ctl.aboutFailure == null
            ? const Waiting()
            : const YfEmpty(
                icon: Ph.listBullets,
                title: 'It is all one piece.',
                detail: 'The channel wrote no chapters, and nobody marked a sponsor.',
              ),
      );
    }
    final most = top > 0 && ctl.length > 0;
    return SliverList.builder(
      itemCount: rows.length + (most ? 1 : 0),
      itemBuilder: (context, i) {
        if (most && i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: YfCard.rows([
              YfRow(
                icon: Ph.fire,
                title: 'Watched most',
                detail: 'at ${clock(top / h.length * ctl.length)}',
                onTap: () => ctl.seek(top / h.length * ctl.length),
              ),
            ]),
          );
        }
        final r = rows[i - (most ? 1 : 0)];
        return ListenableBuilder(
          listenable: ctl.engine?.at ?? ctl,
          builder: (context, child) {
            final on = r.kind == null && ctl.chapter?.start == r.at;
            return Semantics(
              selected: on,
              child: DecoratedBox(
                decoration: BoxDecoration(color: on ? p.accentSoft : null, borderRadius: BorderRadius.circular(14)),
                child: child,
              ),
            );
          },
          child: YfPress(
            onTap: () => ctl.seek(r.at),
            radius: 14,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                spacing: 12,
                children: [
                  if (board != null)
                    ClipRRect(borderRadius: BorderRadius.circular(10), child: Still(board, r.at + 1, width: 96)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          r.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: (r.kind == null ? YfType.strong : YfType.body).copyWith(
                            color: r.kind == null ? p.ink : p.inkSoft,
                          ),
                        ),
                        Wrap(
                          spacing: 7,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (r.kind != null)
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(color: sponsorYellow, borderRadius: BorderRadius.circular(3)),
                              ),
                            Text(clock(r.at), style: YfType.numberSmall.copyWith(color: p.accentText)),
                            if (r.long >= 1)
                              Text('${clock(r.long)} long', style: YfType.numberSmall.copyWith(color: p.inkSoft)),
                          ],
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

/// First what the person put there. What YouTube puts beside it comes below, and never starts by itself unless wanted.
class NextList extends StatelessWidget {
  const NextList({super.key, this.width = 148});

  /// Of the pictures. Beside a video there is less room.
  final double width;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: Listenable.merge([context.app.ctl, context.app.lib]), builder: (c, _) => _all(c));

  Widget _all(BuildContext context) {
    final p = context.yf, app = context.app, lib = app.lib, ctl = app.ctl;
    final r = app.rules.sift(ctl.related);
    return SliverMainAxisGroup(
      slivers: [
        if (lib.queue.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: YfSection(
              'Your queue',
              trailing: TextLink(
                'Clear',
                onTap: () {
                  final old = [...lib.queue];
                  lib.queue.clear();
                  lib.save();
                  ctl.say(
                    'The queue is empty.',
                    action: 'Undo',
                    run: () {
                      lib.queue.insertAll(0, old);
                      lib.save();
                    },
                  );
                },
              ),
            ),
          ),
          SliverReorderableList(
            itemCount: lib.queue.length,
            onReorderItem: (a, b) {
              lib.queue.insert(b, lib.queue.removeAt(a));
              lib.save();
            },
            itemBuilder: (context, i) => Padding(
              key: ValueKey(lib.queue[i].id),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Material(
                color: p.bg,
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: i,
                      child: SizedBox(
                        width: 32,
                        height: 56,
                        child: Icon(Ph.dotsSixVertical, color: p.inkFaint, size: 22),
                      ),
                    ),
                    Expanded(
                      child: VideoRow(
                        lib.queue[i],
                        width: 108,
                        trailing: YfIconButton(
                          icon: Ph.x,
                          label: 'Out of the queue',
                          onTap: () {
                            lib.queue.removeAt(i);
                            lib.save();
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        SliverToBoxAdapter(
          child: YfSwitchRow(
            icon: Ph.skipForward,
            title: 'Play on by itself',
            detail: lib.settings.nextByItself ? 'Something from below follows' : 'It ends when this one ends',
            value: lib.settings.nextByItself,
            onChanged: (v) => lib.set((s) => s.nextByItself = v),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
        if (ctl.about == null && !(ctl.video?.mine ?? false))
          SliverToBoxAdapter(
            child: ctl.aboutFailure == null ? const Waiting() : TroubleCard(ctl.aboutFailure!, again: ctl.askAround),
          ),
        SliverList.separated(
          itemCount: r.show.length,
          itemBuilder: (_, i) => VideoRow(r.show[i], width: width),
          separatorBuilder: (_, _) => const SizedBox(height: 12),
        ),
        // Made only when it comes near, and that is the moment to ask for more.
        if (ctl.moreToCome)
          SliverList.builder(
            itemCount: 1,
            itemBuilder: (_, _) {
              if (r.show.length >= 60) return Center(child: TextLink('More', onTap: ctl.moreRelated));
              WidgetsBinding.instance.addPostFrameCallback((_) => ctl.moreRelated());
              return const Waiting();
            },
          ),
        if (r.hidden.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'Hidden: ${Rules.say(r.hidden)}',
                textAlign: TextAlign.center,
                style: YfType.caption.copyWith(color: p.inkSoft),
              ),
            ),
          ),
      ],
    );
  }
}
