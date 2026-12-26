import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../core/failure.dart';
import '../core/web.dart';

/// Pictures from the internet, kept on the device for a while. They go through [Web] like everything else, so they are counted.
class Pictures {
  Pictures(this.web, this.dir);
  final Web web;
  final Directory dir;
  static const _room = 250 << 20;
  bool _swept = false;

  /// Tests bring their own pictures.
  Future<http.Response> Function(String url)? outside;

  /// What is on its way. Who wants the same picture waits for the same answer.
  final _coming = <String, Future<Uint8List>>{};

  /// Goes up when pictures come again after the internet was away, so that those that are missing are asked for again.
  final back = ValueNotifier<int>(0);
  bool _away = false;

  File _file(String url) => File(p.join(dir.path, '${sha1.convert(utf8.encode(url))}'));

  Future<Uint8List> get(String url) => _coming[url] ??= _get(url).whenComplete(() {
    // Without the braces it would wait for the removed one, which is itself.
    _coming.remove(url);
  });

  /// Addresses without a picture. Not every video has the large one, and asking again does not change that.
  final _none = <String>{};

  Future<Uint8List> _get(String url) async {
    if (_none.contains(url)) throw HttpException('404', uri: Uri.parse(url));
    final f = _file(url);
    try {
      if (f.existsSync()) {
        final b = await f.readAsBytes();
        if (b.isNotEmpty) return b;
      }
    } on FileSystemException {
      // The system cleared its cache just now.
    }
    final http.Response r;
    try {
      r = await (outside?.call(url) ?? web.send('GET', Uri.parse(url), tries: 2));
    } on Failure {
      _away = true;
      rethrow;
    }
    // Trouble on the other side is not a missing picture. It comes later.
    if (r.statusCode >= 500 || r.statusCode == 429) {
      _away = true;
      throw Failure('The picture is late.', why: '${r.statusCode}');
    }
    if (_away) {
      _away = false;
      back.value++;
    }
    if (r.statusCode == 404) _none.add(url);
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw HttpException('${r.statusCode}', uri: Uri.parse(url));
    unawaited(_keep(f, r.bodyBytes));
    return r.bodyBytes;
  }

  /// A file that is no picture. The next time it is loaded again.
  Future<void> forget(String url) async {
    try {
      await _file(url).delete();
    } on FileSystemException {
      // It was not there.
    }
  }

  Future<void> _keep(File f, Uint8List b) async {
    try {
      await dir.create(recursive: true);
      // Beside its place first, so that nobody ever reads half a picture.
      final half = File('${f.path}.new');
      await half.writeAsBytes(b);
      await half.rename(f.path);
      if (_swept) return;
      _swept = true;
      final all = [for (final x in dir.listSync().whereType<File>()) (x, x.statSync())]
        ..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
      var sum = 0;
      for (final (x, s) in all) {
        sum += s.size;
        if (sum > _room) await x.delete();
      }
    } on FileSystemException {
      // No room: then it is loaded again next time.
    }
  }
}

@immutable
class WebImage extends ImageProvider<WebImage> {
  const WebImage(this.pictures, this.url, {this.other, this.width, this.turn = 0});
  final Pictures pictures;
  final String url;

  /// Not every video has the large picture.
  final String? other;

  /// Pixels it is shown in. A picture that is larger is made smaller while it is read, which saves most of the memory.
  final int? width;

  /// Another number is another try.
  final int turn;

  @override
  Future<WebImage> obtainKey(ImageConfiguration c) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(WebImage key, ImageDecoderCallback decode) => OneFrameImageStreamCompleter(
    _load(decode).catchError((Object e) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      throw e;
    }),
    informationCollector: null,
  );

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    try {
      return await _read(url, decode);
    } on Object {
      if (other == null || other == url) rethrow;
      return _read(other!, decode);
    }
  }

  Future<ImageInfo> _read(String u, ImageDecoderCallback decode) async {
    final b = await pictures.get(u);
    try {
      final c = await decode(
        await ui.ImmutableBuffer.fromUint8List(b),
        getTargetSize: width == null
            ? null
            : (w, _) => w > width! ? ui.TargetImageSize(width: width) : const ui.TargetImageSize(),
      );
      final f = await c.getNextFrame();
      c.dispose();
      return ImageInfo(image: f.image);
    } on Object {
      unawaited(pictures.forget(u));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is WebImage && other.url == url && other.width == width && other.turn == turn;
  @override
  int get hashCode => Object.hash(url, width, turn);
}
