import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../youtube/models.dart';

/// Files that yfvp plays, by the end of their name.
final playable = RegExp(
  r'\.(mp4|m4v|mov|mkv|webm|avi|wmv|flv|ts|m2ts|mpg|mpeg|3gp|ogv|mp3|m4a|aac|flac|opus|ogg|wav)$',
  caseSensitive: false,
);

Video ownVideo(String path, {String? name}) {
  final n = name ?? p.basename(path);
  return Video(
    // By name, because the folder of an app gets another path with every update on an iPhone.
    id: 'f${sha1.convert(utf8.encode(n)).toString().substring(0, 16)}',
    title: p.basenameWithoutExtension(n),
    file: path,
  );
}

/// Where a file lies now. An iPhone moves the folder of an app with every update, and the old path leads nowhere then.
Future<String> stillAt(String path) async {
  const mark = '/Documents/';
  final i = path.indexOf(mark);
  if (i < 0 || path.contains('://') || File(path).existsSync()) return path;
  try {
    final now = p.join((await getApplicationDocumentsDirectory()).path, path.substring(i + mark.length));
    return File(now).existsSync() ? now : path;
  } on Object {
    return path;
  }
}

/// The videos behind some paths: files, and what lies directly in folders, in the order a person would count them.
List<Video> ownVideos(Iterable<String> paths) => [
  for (final x in paths)
    if (Directory(x).existsSync())
      for (final f in Directory(
        x,
      ).listSync().whereType<File>().map((f) => f.path).where(playable.hasMatch).toList()..sort(byNumber))
        ownVideo(f)
    else if (playable.hasMatch(x) && File(x).existsSync())
      ownVideo(x),
];

/// Part 2 comes before part 10.
int byNumber(String a, String b) {
  final cut = RegExp(r'\d+|\D+');
  final x = cut.allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
  final y = cut.allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final m = int.tryParse(x[i]), n = int.tryParse(y[i]);
    final c = m != null && n != null ? m.compareTo(n) : x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length - y.length;
}
