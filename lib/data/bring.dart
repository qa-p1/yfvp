import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../core/failure.dart';
import '../core/json.dart';
import '../youtube/models.dart';

/// What was found in a file from another app.
class Brought {
  final follows = <String, Channel>{};
  final seen = <(Video, DateTime, double)>[];
  final lists = <String, List<Video>>{};
  J? own;

  bool get empty => follows.isEmpty && seen.isEmpty && lists.isEmpty && own == null;

  String get says {
    String n(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
    return [
      if (follows.isNotEmpty) n(follows.length, 'channel'),
      if (lists.isNotEmpty) n(lists.length, 'playlist'),
      if (seen.isNotEmpty) '${n(seen.length, 'video')} you watched',
    ].join(', ');
  }

  /// The way into the app is the same for every file: as if yfvp itself had written it.
  J toYfvp() =>
      own ??
      {
        'follows': [for (final c in follows.values) c.toJson()],
        'lists': [
          for (final e in lists.entries)
            {
              'id': 'in-${e.key}',
              'name': e.key,
              'videos': [for (final v in e.value) v.toJson()],
            },
        ],
        'seen': [
          for (final (v, at, pos) in seen) {'v': v.toJson(), 'at': at.millisecondsSinceEpoch, 'pos': pos},
        ],
      };
}

String? _videoId(String? url) => RegExp(r'(?:v=|youtu\.be/|shorts/)([\w-]{11})').firstMatch(url ?? '')?[1];
String? _channelId(String? url) => RegExp(r'(UC[\w-]{22})').firstMatch(url ?? '')?[1];

/// Reads Google Takeout, NewPipe, LibreTube, FreeTube, OPML and yfvp's own file. Everything happens on the device.
Brought bring(String name, Uint8List bytes) {
  final out = Brought();
  _one(name, bytes, out, 0);
  if (out.empty) throw const Failure('There is nothing in this file that yfvp knows.');
  return out;
}

void _one(String name, Uint8List bytes, Brought out, int depth) {
  if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b && bytes[2] == 3) {
    if (depth > 1) return;
    for (final f in ZipDecoder().decodeBytes(bytes).files) {
      if (f.isFile &&
          RegExp(r'\.(json|csv|db|opml|html)$', caseSensitive: false).hasMatch(f.name) &&
          f.size < 200 << 20)
        _one(f.name, f.content, out, depth + 1);
    }
    return;
  }
  final String text;
  try {
    text = utf8.decode(bytes).replaceFirst('\ufeff', '').trim();
  } on FormatException {
    return;
  }
  if (text.startsWith('{') || text.startsWith('[')) {
    try {
      _json(jsonDecode(text), out);
    } on FormatException {
      _lines(text, out);
    }
  } else if (text.contains('<opml')) {
    for (final m in RegExp(r'<outline\b[^>]*>').allMatches(text)) {
      final id = _channelId(RegExp(r'xmlUrl="([^"]*)"').firstMatch(m[0]!)?[1]);
      final title = RegExp(r'(?:title|text)="([^"]*)"').firstMatch(m[0]!)?[1];
      if (id != null) out.follows[id] = Channel(id: id, name: title?.replaceAll('&amp;', '&') ?? id);
    }
  } else {
    _csv(name, text, out);
  }
}

void _json(Object? j, Brought out) {
  final m = asMap(j);
  if (m != null && m['yfvp'] == 1) {
    out.own = m;
    return;
  }
  // NewPipe and LibreTube write their channels in the same way.
  for (final s in asList(m?['subscriptions'] ?? m?['localSubscriptions']).map(asMap)) {
    final id = _channelId(asStr(s?['url']) ?? asStr(s?['channelId']));
    if (id != null) out.follows[id] = Channel(id: id, name: asStr(s?['name']) ?? id, avatar: asStr(s?['avatar']));
  }
  for (final p in asList(m?['playlists'] ?? m?['localPlaylists']).map(asMap)) {
    final name = asStr(p?['name']) ?? asStr(asMap(p?['playlist'])?['name']);
    final videos = [
      for (final v in asList(p?['videos']))
        if (_videoId(asStr(v) ?? asStr(asMap(v)?['url'])) ?? asStr(asMap(v)?['videoId']) case final id?)
          Video(id: id, title: asStr(asMap(v)?['title']) ?? 'Video', channel: asStr(asMap(v)?['uploader']) ?? ''),
    ];
    if (name != null && videos.isNotEmpty) out.lists[name] = videos;
  }
  for (final h in asList(m?['watchHistory']).map(asMap)) {
    final id = asStr(h?['videoId']), title = asStr(h?['title']);
    if (id != null && title != null)
      out.seen.add((
        Video(id: id, title: title, channel: asStr(h?['uploader']) ?? '', seconds: asInt(h?['duration'])),
        DateTime.now(),
        0,
      ));
  }
  // Takeout's history: a list of "Watched …".
  for (final h in (j is List ? j : const <Object?>[]).map(asMap)) {
    final id = _videoId(asStr(h?['titleUrl'])), at = DateTime.tryParse(asStr(h?['time']) ?? '');
    final by = asMap(asList(h?['subtitles']).firstOrNull);
    if (id == null || at == null || by == null) continue;
    out.seen.add((
      Video(
        id: id,
        title: (asStr(h?['title']) ?? '').replaceFirst(RegExp(r'^Watched '), ''),
        channel: asStr(by['name']) ?? '',
        channelId: _channelId(asStr(by['url'])),
      ),
      at.toLocal(),
      0,
    ));
  }
  if (m != null) _freeTube(m, out);
}

/// FreeTube writes one JSON per line.
void _lines(String text, Brought out) {
  for (final l in const LineSplitter().convert(text)) {
    try {
      final m = asMap(jsonDecode(l));
      if (m != null) _freeTube(m, out);
    } on FormatException {
      continue;
    }
  }
}

void _freeTube(J m, Brought out) {
  if (m['subscriptions'] is List && m['_id'] != null) {
    for (final s in asList(m['subscriptions']).map(asMap)) {
      final id = _channelId(asStr(s?['id']));
      if (id != null) out.follows[id] = Channel(id: id, name: asStr(s?['name']) ?? id, avatar: asStr(s?['thumbnail']));
    }
  }
  final id = asStr(m['videoId']), title = asStr(m['title']), at = asInt(m['timeWatched']);
  if (id != null && title != null && at != null) {
    out.seen.add((
      Video(
        id: id,
        title: title,
        channel: asStr(m['author']) ?? '',
        channelId: asStr(m['authorId']),
        seconds: asInt(m['lengthSeconds']),
      ),
      DateTime.fromMillisecondsSinceEpoch(at),
      (asInt(m['watchProgress']) ?? 0).toDouble(),
    ));
  }
  final name = asStr(m['playlistName']);
  if (name != null) {
    final v = [
      for (final x in asList(m['videos']).map(asMap))
        if ((asStr(x?['videoId']), asStr(x?['title'])) case (final id?, final t?))
          Video(
            id: id,
            title: t,
            channel: asStr(x?['author']) ?? '',
            channelId: asStr(x?['authorId']),
            seconds: asInt(x?['lengthSeconds']),
          ),
    ];
    if (v.isNotEmpty) out.lists[name] = v;
  }
}

void _csv(String name, String text, Brought out) {
  final rows = readCsv(text);
  if (rows.length < 2) return;
  var channels = 0;
  for (final r in rows.skip(1)) {
    final id = r.isEmpty ? null : _channelId(r[0]) ?? (r.length > 1 ? _channelId(r[1]) : null);
    if (id == null) continue;
    out.follows[id] = Channel(id: id, name: r.length > 2 && r[2].isNotEmpty ? r[2] : id);
    channels++;
  }
  if (channels > 0) return;
  final ids = [
    for (final r in rows)
      if (r.isNotEmpty && RegExp(r'^[\w-]{11}$').hasMatch(r[0].trim())) r[0].trim(),
  ];
  if (ids.isEmpty) return;
  final title = name
      .split('/')
      .last
      .replaceFirst(RegExp(r'\.csv$', caseSensitive: false), '')
      .replaceFirst(RegExp(r'[- ]videos$', caseSensitive: false), '');
  out.lists[title] = [for (final id in ids) Video(id: id, title: 'Video $id')];
}

List<List<String>> readCsv(String s) {
  final rows = <List<String>>[];
  var row = <String>[], cell = StringBuffer(), quoted = false;
  void endRow() {
    row.add('$cell');
    cell = StringBuffer();
    if (row.length > 1 || row.first.isNotEmpty) rows.add(row);
    row = [];
  }

  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (quoted) {
      if (c == '"' && i + 1 < s.length && s[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (c == '"') {
        quoted = false;
      } else {
        cell.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      row.add('$cell');
      cell = StringBuffer();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  endRow();
  return rows;
}
