import 'dart:convert';

import '../core/json.dart';
import '../core/web.dart';
import 'models.dart';

Future<List<Line>> loadCaption(Web web, Caption c, {String? into, String agent = ''}) async {
  final u = Uri.parse(c.url);
  final res = await web.send(
    'GET',
    u.replace(queryParameters: {...u.queryParameters, 'fmt': 'json3', 'tlang': ?into}),
    headers: {if (agent.isNotEmpty) 'User-Agent': agent},
    tries: 2,
  );
  if (res.statusCode != 200) return const [];
  return readCaption(utf8.decode(res.bodyBytes, allowMalformed: true));
}

/// Both ways YouTube writes captions, and the files people have next to their own videos (srt, vtt).
List<Line> readCaption(String s) {
  final t = s.trimLeft();
  final raw = t.startsWith('{') ? _json3(t) : _blocks(t);
  final out = <Line>[];
  for (var i = 0; i < raw.length; i++) {
    final l = raw[i];
    final text = l.text.replaceAll(RegExp(r'\s*\n\s*'), '\n').trim();
    if (text.isEmpty) continue;
    // A machine's captions overlap: the next line starts while this one still stands.
    final next = i + 1 < raw.length ? raw[i + 1].start : double.infinity;
    out.add(Line(l.start, l.end > next && next > l.start ? next : l.end, text));
  }
  return out;
}

List<Line> _json3(String s) {
  try {
    return [
      for (final e in asList(asMap(jsonDecode(s))?['events']).map(asMap).nonNulls)
        if (e['segs'] != null && e['aAppend'] != 1)
          if ((asInt(e['tStartMs']) ?? 0, asInt(e['dDurationMs']) ?? 0) case (final a, final d))
            Line(a / 1000, (a + d) / 1000, asList(e['segs']).map((x) => asStr(asMap(x)?['utf8']) ?? '').join()),
    ];
  } on FormatException {
    return const [];
  }
}

List<Line> _blocks(String s) {
  double at(Match m, int i) =>
      (int.tryParse(m[i] ?? '') ?? 0) * 3600 +
      int.parse(m[i + 1]!) * 60 +
      double.parse(m[i + 2]!.replaceFirst(',', '.'));
  final time = RegExp(r'(?:(\d+):)?(\d{1,2}):(\d{2}[.,]\d{1,3})\s*-->\s*(?:(\d+):)?(\d{1,2}):(\d{2}[.,]\d{1,3})');
  return [
    for (final b in s.replaceAll('\r', '').split(RegExp(r'\n\s*\n')))
      if (time.firstMatch(b) case final m?)
        Line(
          at(m, 1),
          at(m, 4),
          b
              .substring(m.end)
              .split('\n')
              .skip(1)
              .join('\n')
              .replaceAll(RegExp(r'<[^>]+>|\{\\[^}]*\}'), '')
              .replaceAll('&nbsp;', ' ')
              .replaceAll('&amp;', '&')
              .replaceAll('&gt;', '>')
              .replaceAll('&lt;', '<'),
        ),
  ];
}

/// The line that is said at [t].
Line? lineAt(List<Line> l, double t) {
  var a = 0, b = l.length - 1;
  while (a <= b) {
    final m = (a + b) >> 1;
    if (l[m].start > t) {
      b = m - 1;
    } else if (l[m].end <= t) {
      a = m + 1;
    } else {
      return l[m];
    }
  }
  return null;
}
