import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../data/rules.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/brand.dart';
import '../ui/download.dart';
import '../ui/menu.dart';
import '../ui/sheets.dart';
import '../youtube/captions.dart';
import '../youtube/links.dart';
import '../youtube/models.dart';

enum Beside { comments, next, parts, words }

/// Everything below or beside the video.
class WatchBody extends StatefulWidget {
  const WatchBody({super.key, this.only});

  /// On a computer the facts stand under the video and the rest beside it.
  final bool? only;
  @override
  State<WatchBody> createState() => _WatchBodyState();
}

class _WatchBodyState extends State<WatchBody> {
  Beside? _tab;
  String? _of;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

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
          _tab = null;
          if (_scroll.hasClients)
            WidgetsBinding.instance.addPostFrameCallback((_) => _scroll.hasClients ? _scroll.jumpTo(0) : null);
        }
        final tab = _tab ?? (v.mine ? (ctl.lines.isEmpty ? Beside.next : Beside.words) : Beside.comments);
        final pad = EdgeInsets.fromLTRB(20, 14, 20, 40 + MediaQuery.paddingOf(context).bottom);
        final facts = _Facts(v);
        final tabs = _Tabs(value: tab, onChanged: (t) => setState(() => _tab = t));
        final slivers = [
          if (widget.only != false) SliverToBoxAdapter(child: facts),
          if (widget.only == null) const SliverToBoxAdapter(child: SizedBox(height: 14)),
          if (widget.only != true) ...[
            SliverToBoxAdapter(child: tabs),
            const SliverToBoxAdapter(child: SizedBox(height: 14)),
            switch (tab) {
              Beside.words => _Words(key: ValueKey('w${v.id}'), scroll: _scroll),
              Beside.parts => const _Parts(),
              Beside.comments => _Comments(key: ValueKey('c${v.id}')),
              Beside.next => const _Next(),
            },
          ],
        ];
        return SizedBox.expand(
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverPadding(
                padding: widget.only == null ? pad : EdgeInsets.fromLTRB(14, 14, 14, pad.bottom),
                sliver: SliverMainAxisGroup(slivers: slivers),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Facts extends StatefulWidget {
  const _Facts(this.v);
  final Video v;
  @override
  State<_Facts> createState() => _FactsState();
}

class _FactsState extends State<_Facts> {
  bool _more = false;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, ctl = app.ctl, lib = app.lib, v = widget.v, a = ctl.about;
    final title = app.rules.title(v), loud = title != v.title;
    final text = a?.text ?? ctl.stream?.text ?? '';
    final on = lib.isFollowing(v.channelId);
    final facts = [
      if (v.views != null) '${count(v.views!)} ${v.live ? 'watching' : 'views'}',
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
                  onTap: v.channelId == null
                      ? null
                      : () => openChannel(context, v.channelId!, name: v.channel, avatar: v.avatar),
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
                              Text(
                                '${count(a!.followers!)} followers',
                                style: YfType.caption.copyWith(color: p.inkSoft),
                              ),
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
  const _Tabs({required this.value, required this.onChanged});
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
              for (final b in Beside.values)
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

/// A text in which times jump, and links and names open.
class LinkedText extends StatefulWidget {
  const LinkedText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;
  @override
  State<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<LinkedText> {
  final _taps = <TapGestureRecognizer>[];
  static final _find = RegExp(r'(https?://[^\s<>"]+)|(?<![\d:])((?:\d{1,2}:)?\d{1,2}:\d{2})(?![\d:])');

  @override
  void dispose() {
    for (final t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _open(String url) async {
    final app = context.app;
    final g = Goal.of(url);
    if (g is ToVideo) {
      await app.ctl.open(
        Video(id: g.id, title: 'Video'),
        at: g.at > 0 ? g.at : null,
      );
      return;
    }
    if (g is ToChannel) {
      openChannel(context, g.id);
      return;
    }
    // YouTube counts who opens a link through an address of its own. The real one stands inside it.
    final u = Uri.parse(url);
    await openOutside(u.path == '/redirect' && u.queryParameters['q'] != null ? Uri.parse(u.queryParameters['q']!) : u);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf, ctl = context.app.ctl;
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
    TapGestureRecognizer tap(VoidCallback f) {
      final t = TapGestureRecognizer()..onTap = f;
      _taps.add(t);
      return t;
    }

    final spans = <TextSpan>[];
    var from = 0;
    final link = TextStyle(color: p.accentText, fontWeight: FontWeight.w600);
    for (final m in _find.allMatches(widget.text)) {
      spans.add(TextSpan(text: widget.text.substring(from, m.start)));
      if (m[1] != null) {
        final u = m[1]!.replaceFirst(RegExp(r'[.,)]+$'), '');
        spans.add(
          TextSpan(
            text: u.replaceFirst(RegExp(r'^https?://(www\.)?'), ''),
            style: link,
            recognizer: tap(() => _open(u)),
          ),
        );
        spans.add(TextSpan(text: m[1]!.substring(u.length)));
      } else {
        final t = readClock(m[2])!.toDouble();
        spans.add(TextSpan(text: m[2], style: link, recognizer: tap(() => ctl.seek(t))));
      }
      from = m.end;
    }
    spans.add(TextSpan(text: widget.text.substring(from)));
    return Text.rich(
      TextSpan(children: spans),
      style: (widget.style ?? YfType.body).copyWith(color: p.ink),
    );
  }
}

/// What is said, line by line. It follows the video, and a tap jumps.
class _Words extends StatefulWidget {
  const _Words({super.key, required this.scroll});
  final ScrollController scroll;
  @override
  State<_Words> createState() => _WordsState();
}

class _WordsState extends State<_Words> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final p = context.yf, ctl = context.app.ctl;
    if (ctl.lines.isEmpty) {
      return SliverToBoxAdapter(
        child: YfEmpty(
          icon: Ph.closedCaptioning,
          title: 'No words yet.',
          detail: ctl.stream?.captions.isEmpty ?? true
              ? 'Nobody wrote captions for this video, and YouTube has none.'
              : 'They are on their way.',
        ),
      );
    }
    final q = _q.trim().toLowerCase();
    final lines = q.isEmpty ? ctl.lines : ctl.lines.where((l) => l.text.toLowerCase().contains(q)).toList();
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: YfField(
              hint: 'Find a word in this video',
              icon: Ph.magnifyingGlass,
              onPage: true,
              onChanged: (t) => setState(() => _q = t),
            ),
          ),
        ),
        if (lines.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('Nobody says that in this video.', style: YfType.body.copyWith(color: p.inkSoft)),
            ),
          ),
        SliverList.builder(
          itemCount: lines.length,
          itemBuilder: (context, i) => ListenableBuilder(
            listenable: ctl.engine?.at ?? ctl,
            builder: (context, child) {
              final on = identical(lineAt(ctl.lines, ctl.at), lines[i]);
              return DecoratedBox(
                decoration: BoxDecoration(color: on ? p.accentSoft : null, borderRadius: BorderRadius.circular(14)),
                child: child,
              );
            },
            child: YfPress(
              onTap: () => ctl.seek(lines[i].start),
              radius: 14,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 52,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(clock(lines[i].start), style: YfType.numberSmall.copyWith(color: p.accentText)),
                      ),
                    ),
                    Expanded(child: _marked(context, lines[i].text.replaceAll('\n', ' '), q)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _marked(BuildContext context, String t, String q) {
    final style = YfType.body.copyWith(color: context.yf.ink);
    final i = q.isEmpty ? -1 : t.toLowerCase().indexOf(q);
    if (i < 0) return Text(t, style: style);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: t.substring(0, i)),
          TextSpan(
            text: t.substring(i, i + q.length),
            style: const TextStyle(backgroundColor: sponsorYellow, color: Color(0xFF121416)),
          ),
          TextSpan(text: t.substring(i + q.length)),
        ],
      ),
      style: style,
    );
  }
}

class _Parts extends StatelessWidget {
  const _Parts();

  @override
  Widget build(BuildContext context) {
    final p = context.yf, ctl = context.app.ctl;
    final rows = <(double, String, String?)>[
      for (final c in ctl.chapters) (c.start, c.title, null),
      for (final x in ctl.parts) (x.start, x.kind.title, clock(x.end - x.start)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final h = ctl.about?.heat ?? const <double>[];
    var top = 0;
    // The very start is always watched most. That says nothing.
    for (var i = 4; i < h.length; i++) {
      if (top == 0 || h[i] > h[top]) top = i;
    }
    if (rows.isEmpty && h.isEmpty) {
      return const SliverToBoxAdapter(
        child: YfEmpty(
          icon: Ph.listBullets,
          title: 'It is all one piece.',
          detail: 'The channel wrote no chapters, and nobody marked a sponsor.',
        ),
      );
    }
    return SliverList.list(
      children: [
        if (top > 0 && ctl.length > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: YfCard.rows([
              YfRow(
                icon: Ph.fire,
                title: 'Watched most',
                detail: 'at ${clock(top / h.length * ctl.length)}',
                onTap: () => ctl.seek(top / h.length * ctl.length),
              ),
            ]),
          ),
        for (final (at, title, len) in rows)
          ListenableBuilder(
            listenable: ctl.engine?.at ?? ctl,
            builder: (context, child) => DecoratedBox(
              decoration: BoxDecoration(
                color: len == null && ctl.chapter?.start == at ? p.accentSoft : null,
                borderRadius: BorderRadius.circular(14),
              ),
              child: child,
            ),
            child: YfPress(
              onTap: () => ctl.seek(at),
              radius: 14,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                child: Row(
                  children: [
                    SizedBox(
                      width: 62,
                      child: Text(clock(at), style: YfType.numberSmall.copyWith(color: p.accentText)),
                    ),
                    Expanded(
                      child: Text(
                        title,
                        style: (len == null ? YfType.strong : YfType.body).copyWith(
                          color: len == null ? p.ink : p.inkSoft,
                        ),
                      ),
                    ),
                    if (len != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Row(
                          spacing: 6,
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(color: sponsorYellow, borderRadius: BorderRadius.circular(3)),
                            ),
                            Text(len, style: YfType.numberSmall.copyWith(color: p.inkSoft)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Comments extends StatefulWidget {
  const _Comments({super.key});
  @override
  State<_Comments> createState() => _CommentsState();
}

class _CommentsState extends State<_Comments> {
  final _all = <Comment>[];
  final _replies = <String, List<Comment>>{};
  String? _next, _newest, _top;
  bool _busy = false, _started = false, _byNew = false;
  Failure? _failure;
  int _hidden = 0;

  Future<void> _load(String token, {bool fresh = false}) async {
    if (_busy) return;
    _busy = true;
    final app = context.app;
    if (fresh) {
      _all.clear();
      _hidden = 0;
    }
    if (mounted) setState(() => _failure = null);
    try {
      final p = await app.yt.comments(token);
      if (!mounted) return;
      for (final c in p.comments) {
        if (app.lib.settings.noSpam && Rules.spam(c)) {
          _hidden++;
        } else {
          _all.add(c);
        }
      }
      _next = p.next;
      _newest ??= p.newestToken;
    } on Failure catch (e) {
      _failure = e;
    } on Object catch (e) {
      _failure = Failure('The comments do not want to load.', why: '$e');
    }
    _busy = false;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, ctl = app.ctl;
    final first = ctl.about?.commentsToken;
    if (first != null && !_started) {
      _started = true;
      _top = first;
      scheduleMicrotask(() => mounted ? _load(first) : null);
    }
    if (ctl.about != null && first == null) {
      return const SliverToBoxAdapter(
        child: YfEmpty(icon: Ph.chatCircle, title: 'No comments here.', detail: 'The channel turned them off.'),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        if (_newest != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: YfChips<bool>(
                value: _byNew,
                choices: const [YfChoice(false, 'Best first'), YfChoice(true, 'Newest first')],
                onChanged: (n) {
                  setState(() => _byNew = n);
                  _load(n ? _newest! : _top!, fresh: true);
                },
              ),
            ),
          ),
        SliverList.builder(
          itemCount: _all.length + 1,
          itemBuilder: (context, i) {
            if (i < _all.length) return _comment(context, _all[i]);
            if (_failure != null)
              return TroubleCard(_failure!, again: () => _load(_next ?? (_byNew ? _newest! : _top!)));
            if (_next != null && !_busy) scheduleMicrotask(() => mounted && _next != null ? _load(_next!) : null);
            if (_busy || _next != null || !_started) return const Waiting();
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                _hidden > 0 ? 'That is all. $_hidden with advertising left out.' : 'That is all.',
                textAlign: TextAlign.center,
                style: YfType.caption.copyWith(color: p.inkSoft),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _comment(BuildContext context, Comment c, {bool reply = false}) {
    final p = context.yf, app = context.app;
    // A reply has no replies of its own, whatever YouTube sends.
    final open = reply ? null : _replies[c.id];
    return Padding(
      padding: EdgeInsets.only(bottom: 16, left: reply ? 44 : 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          GestureDetector(
            onTap: c.channelId == null ? null : () => openChannel(context, c.channelId!, name: c.by, avatar: c.avatar),
            child: Avatar(name: c.by, url: c.avatar, size: reply ? 28 : 34),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(c.by, style: YfType.strong.copyWith(fontSize: 14, color: c.maker ? p.accentText : p.ink)),
                    Text(
                      [if (c.pinned) 'pinned', c.when, if (c.hearted) 'loved by the channel'].join(', '),
                      style: YfType.caption.copyWith(color: p.inkSoft),
                    ),
                  ],
                ),
                LinkedText(c.text),
                Row(
                  children: [
                    if (c.likes != null) ...[
                      Icon(Ph.thumbsUp, size: 15, color: p.inkSoft),
                      const SizedBox(width: 5),
                      Text(c.likes!, style: YfType.numberSmall.copyWith(color: p.inkSoft)),
                      const SizedBox(width: 8),
                    ],
                    if (c.repliesToken != null && !reply)
                      TextLink(
                        open == null ? '${c.replies} ${c.replies == 1 ? 'reply' : 'replies'}' : 'Hide the replies',
                        onTap: () async {
                          if (open != null) {
                            setState(() => _replies.remove(c.id));
                            return;
                          }
                          try {
                            final r = await app.yt.comments(c.repliesToken!);
                            if (mounted) setState(() => _replies[c.id] = r.comments);
                          } on Failure catch (e) {
                            app.ctl.say(e.say);
                          }
                        },
                      ),
                  ],
                ),
                if (open != null)
                  for (final r in open)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Transform.translate(
                        offset: const Offset(-44, 0),
                        child: _comment(context, r, reply: true),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// First what the person put there. What YouTube puts beside it comes below, and never starts by itself unless wanted.
class _Next extends StatelessWidget {
  const _Next();

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, lib = app.lib, ctl = app.ctl;
    final r = app.rules.sift(ctl.about?.related ?? const []);
    return SliverMainAxisGroup(
      slivers: [
        if (lib.queue.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: YfSection(
              'Your queue',
              trailing: TextLink(
                'Clear',
                onTap: () {
                  lib.queue.clear();
                  lib.save();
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
        if (ctl.about == null && !(ctl.video?.mine ?? false)) const SliverToBoxAdapter(child: Waiting()),
        SliverList.separated(
          itemCount: r.show.length,
          itemBuilder: (_, i) => VideoRow(r.show[i]),
          separatorBuilder: (_, _) => const SizedBox(height: 12),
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
