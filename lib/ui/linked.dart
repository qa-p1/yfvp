import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../youtube/links.dart';
import '../youtube/models.dart';
import 'app.dart';
import 'bits.dart';
import 'menu.dart';
import 'sheets.dart';

/// A text in which times jump, and links and names open.
class LinkedText extends StatefulWidget {
  const LinkedText(this.text, {super.key, this.style, this.maxLines});
  final String text;
  final TextStyle? style;
  final int? maxLines;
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
        Video(id: g.id, title: ''),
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
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
      style: (widget.style ?? YfType.body).copyWith(color: p.ink),
    );
  }
}

/// A long text shows only its beginning, until somebody wants the rest.
class Folded extends StatefulWidget {
  const Folded(this.text, {super.key});
  final String text;
  static const _lines = 5;
  @override
  State<Folded> createState() => _FoldedState();
}

class _FoldedState extends State<Folded> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final long = widget.text.length > 280 || '\n'.allMatches(widget.text).length >= Folded._lines;
    if (!long) return LinkedText(widget.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinkedText(widget.text, maxLines: _open ? null : Folded._lines),
        Transform.translate(
          offset: const Offset(-8, 0),
          child: TextLink(_open ? 'Less' : 'More', onTap: () => setState(() => _open = !_open)),
        ),
      ],
    );
  }
}
