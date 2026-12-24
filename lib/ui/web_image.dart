import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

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

  Future<Uint8List> get(String url) async {
    final f = File(p.join(dir.path, '${sha1.convert(utf8.encode(url))}'));
    if (f.existsSync()) return f.readAsBytes();
    final r = await (outside?.call(url) ?? web.send('GET', Uri.parse(url), tries: 2));
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw HttpException('${r.statusCode}', uri: Uri.parse(url));
    unawaited(_keep(f, r.bodyBytes));
    return r.bodyBytes;
  }

  Future<void> _keep(File f, Uint8List b) async {
    try {
      await dir.create(recursive: true);
      await f.writeAsBytes(b);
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
  const WebImage(this.pictures, this.url, {this.other});
  final Pictures pictures;
  final String url;

  /// Not every video has the large picture.
  final String? other;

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
    Uint8List b;
    try {
      b = await pictures.get(url);
    } on Object {
      if (other == null) rethrow;
      b = await pictures.get(other!);
    }
    final c = await decode(await ui.ImmutableBuffer.fromUint8List(b));
    final f = await c.getNextFrame();
    return ImageInfo(image: f.image);
  }

  @override
  bool operator ==(Object other) => other is WebImage && other.url == url;
  @override
  int get hashCode => url.hashCode;
}
