import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../youtube/models.dart';
import 'app.dart';
import 'brand.dart';

/// Whether the words follow the video. A finger that scrolls away ends that, and [back] is the way to it again.
class Following extends ChangeNotifier {
  VoidCallback? back;

  void set(VoidCallback? way) {
    if ((back == null) == (way == null)) return;
    back = way;
    notifyListeners();
  }
}

/// The way back to the words that are said now. It floats over the list.
class BackToNow extends StatelessWidget {
  const BackToNow(this.follow, {super.key});
  final Following follow;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: follow,
    builder: (context, _) {
      final p = context.yf, way = follow.back;
      return AnimatedSwitcher(
        duration: context.yfCalm ? Duration.zero : YfMotion.quick,
        child: way == null
            ? const SizedBox()
            : YfPress(
                onTap: way,
                radius: 22,
                color: p.accent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  child: Text('To what is said now', style: YfType.strong.copyWith(color: p.onAccent)),
                ),
              ),
      );
    },
  );
}

/// What is said, line by line. It follows the video, and a tap jumps.
class WordsList extends StatefulWidget {
  const WordsList({super.key, required this.scroll, required this.follow, this.alone = false});
  final ScrollController scroll;
  final Following follow;

  /// Nothing else stands above it, so it may go to its place at once.
  final bool alone;
  @override
  State<WordsList> createState() => _WordsListState();
}

class _WordsListState extends State<WordsList> {
  final _list = GlobalKey(), _now = ValueNotifier<int>(-1);
  String _q = '';
  bool _following = false, _moving = false;
  Listenable? _at;

  // How high each line is, for this width and this size of letters.
  List<Line>? _of;
  double _wide = 0;
  TextScaler _scale = TextScaler.noScaling;
  final _high = <double>[];

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_scrolled);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _tick();
      if (widget.alone) {
        _go(jump: true);
      } else {
        _look();
      }
    });
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_scrolled);
    _at?.removeListener(_tick);
    final f = widget.follow;
    WidgetsBinding.instance.addPostFrameCallback((_) => f.set(null));
    _now.dispose();
    super.dispose();
  }

  double _height(List<Line> l, int i) {
    if (!identical(_of, l)) {
      _of = l;
      _high.clear();
    }
    while (_high.length <= i) {
      final t = TextPainter(
        text: TextSpan(text: _plain(l[_high.length]), style: YfType.body),
        textDirection: TextDirection.ltr,
        textScaler: _scale,
      )..layout(maxWidth: max(40, _wide - _left - _side * 2));
      _high.add(t.height.ceilToDouble() + 19);
      t.dispose();
    }
    return _high[i];
  }

  static const _left = 52.0, _side = 12.0;
  static String _plain(Line l) => l.text.replaceAll('\n', ' ');

  /// The line that was said last.
  static int _lineOf(List<Line> l, double t) {
    var a = 0, b = l.length - 1;
    while (a <= b) {
      final m = (a + b) >> 1;
      l[m].start <= t + 0.05 ? a = m + 1 : b = m - 1;
    }
    return a - 1;
  }

  void _tick() {
    if (!mounted) return;
    final ctl = context.app.ctl, i = _lineOf(ctl.lines, ctl.at);
    if (i == _now.value) return;
    _now.value = i;
    if (_following && _q.isEmpty) _go();
  }

  /// Where the line of now is, from the top of what is seen. Null when nothing is there to look at.
  double? _place() {
    final i = _now.value, l = context.app.ctl.lines, box = _list.currentContext?.findRenderObject();
    if (i < 0 || i >= l.length || !widget.scroll.hasClients || box is! RenderSliver || box.geometry == null)
      return null;
    var y = box.constraints.precedingScrollExtent;
    for (var n = 0; n < i; n++) {
      y += _height(l, n);
    }
    return y;
  }

  Future<void> _go({bool jump = false}) async {
    final y = _place();
    if (y == null) return;
    final p = widget.scroll.position, to = (y - p.viewportDimension * 0.3).clamp(0.0, p.maxScrollExtent);
    _following = true;
    widget.follow.set(null);
    _moving = true;
    if (jump || context.yfCalm || (to - p.pixels).abs() > p.viewportDimension * 3) {
      p.jumpTo(to);
    } else {
      await p.animateTo(to, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    }
    _moving = false;
  }

  void _scrolled() {
    if (_moving || !mounted) return;
    _look();
  }

  /// It follows as long as the line of now can be seen.
  void _look() {
    final y = _place();
    if (y == null || _q.isNotEmpty) return widget.follow.set(null);
    final p = widget.scroll.position, on = y > p.pixels - 30 && y < p.pixels + p.viewportDimension - 60;
    _following = on;
    // Only somebody who reads the words needs the way back, not who is further up on the page.
    final top = (_list.currentContext!.findRenderObject()! as RenderSliver).constraints.precedingScrollExtent;
    final reads = p.pixels + p.viewportDimension * 0.7 > top;
    widget.follow.set(on || !reads ? null : _go);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf, ctl = context.app.ctl;
    final at = ctl.engine?.at;
    if (!identical(at, _at)) {
      _at?.removeListener(_tick);
      (_at = at)?.addListener(_tick);
    }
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
    final q = _q.trim().toLowerCase(), all = ctl.lines;
    final hits = q.isEmpty
        ? null
        : [
            for (var i = 0; i < all.length; i++)
              if (all[i].text.toLowerCase().contains(q)) i,
          ];
    final scale = MediaQuery.textScalerOf(context);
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
        if (hits != null && hits.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('Nobody says that in this video.', style: YfType.body.copyWith(color: p.inkSoft)),
            ),
          ),
        if (hits != null)
          SliverList.builder(itemCount: hits.length, itemBuilder: (context, i) => _line(context, all, hits[i], q))
        else
          SliverLayoutBuilder(
            builder: (context, c) {
              if (c.crossAxisExtent != _wide || scale != _scale) {
                _wide = c.crossAxisExtent;
                _scale = scale;
                _high.clear();
              }
              return SliverVariedExtentList.builder(
                key: _list,
                itemCount: all.length,
                itemExtentBuilder: (i, _) => i < all.length ? _height(all, i) : null,
                itemBuilder: (context, i) => _line(context, all, i, q),
              );
            },
          ),
      ],
    );
  }

  Widget _line(BuildContext context, List<Line> all, int i, String q) {
    final p = context.yf, l = all[i];
    return ValueListenableBuilder(
      valueListenable: _now,
      builder: (context, now, child) => DecoratedBox(
        decoration: BoxDecoration(color: now == i ? p.accentSoft : null, borderRadius: BorderRadius.circular(14)),
        child: child,
      ),
      child: YfPress(
        onTap: () => context.app.ctl.seek(l.start),
        radius: 14,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _side, vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _left,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    clock(l.start),
                    maxLines: 1,
                    softWrap: false,
                    style: YfType.numberSmall.copyWith(color: p.accentText),
                  ),
                ),
              ),
              Expanded(child: _marked(context, _plain(l), q)),
            ],
          ),
        ),
      ),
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
