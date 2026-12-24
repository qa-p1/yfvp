import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../core/json.dart';
import '../core/web.dart';

/// A part that people marked for SponsorBlock.
class Part {
  const Part(this.start, this.end, this.kind);
  final double start;
  final double end;
  final PartKind kind;
}

enum PartKind {
  sponsor('Sponsors', 'sponsor'),
  selfpromo('Advertising for themselves', 'their own advertising'),
  interaction('“Like and subscribe”', '“like and subscribe”'),
  intro('Intros', 'the intro'),
  outro('End cards and credits', 'the end card'),
  preview('Previews and recaps', 'a preview'),
  // ignore: constant_identifier_names
  music_offtopic('Talking in music videos', 'a part without music'),
  filler('Jokes and side stories', 'a side story');

  const PartKind(this.title, this.said);
  final String title;
  final String said;
}

class SponsorBlock {
  SponsorBlock(this.web);
  final Web web;

  /// Only the first 4 letters of the scrambled id leave the device. Hundreds of videos share them, and the right one is picked here.
  Future<List<Part>> parts(String id) async {
    final hash = '${sha256.convert(utf8.encode(id))}'.substring(0, 4);
    final j = await web.getJson(
      Uri.https('sponsor.ajay.app', '/api/skipSegments/$hash', {
        'categories': jsonEncode([for (final k in PartKind.values) k.name]),
        'actionTypes': '["skip"]',
      }),
    );
    return readParts(j, id);
  }
}

List<Part> readParts(Object? j, String id) {
  final out = <Part>[];
  for (final v in asList(j).map(asMap)) {
    if (v?['videoID'] != id) continue;
    for (final s in asList(v?['segments']).map(asMap)) {
      final a = dig(s, ['segment', 0]), b = dig(s, ['segment', 1]);
      final kind = PartKind.values.where((k) => k.name == s?['category']).firstOrNull;
      if (a is num && b is num && b - a > 0.5 && kind != null) out.add(Part(a.toDouble(), b.toDouble(), kind));
    }
  }
  return out..sort((a, b) => a.start.compareTo(b.start));
}

class Votes {
  const Votes(this.likes, this.dislikes);
  final int likes;
  final int dislikes;
  int? get percent => likes + dislikes == 0 ? null : (likes * 100 / (likes + dislikes)).floor();
}

/// YouTube hides the dislikes. People with the Return YouTube Dislike extension count them together, the rest is an estimate.
Future<Votes?> loadVotes(Web web, String id) async {
  final j = asMap(await web.getJson(Uri.https('returnyoutubedislikeapi.com', '/votes', {'videoId': id})));
  final l = asInt(j?['likes']), d = asInt(j?['dislikes']);
  return l == null || d == null ? null : Votes(l, d);
}
