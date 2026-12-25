import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yfvp/core/web.dart';
import 'package:yfvp/player/engine.dart';
import 'package:yfvp/ui/app.dart';

/// Plays nothing, but remembers everything it was told.
class FakeEngine extends Engine {
  FakeEngine({this.picture});
  final Widget Function()? picture;
  final said = <String>[];
  Source? source;
  double speed = 1, level = 1;

  @override
  Future<void> open(Source s) async {
    source = s;
    said.add('open');
    speed = s.rate;
    at.value = s.start;
    if (length.value == 0) length.value = 600;
    size.value = const Size(1920, 1080);
    playing.value = s.play;
  }

  @override
  Future<void> play() async => playing.value = true;
  @override
  Future<void> pause() async => playing.value = false;
  @override
  Future<void> seek(double to, {bool exact = true}) async => at.value = to;
  @override
  Future<void> rate(double r) async => speed = r;
  @override
  Future<void> volume(double v) async => level = v;
  @override
  Future<void> limit(int width, int height) async {}
  @override
  Future<void> fill(bool on) async => said.add('fill $on');
  @override
  Future<void> close() async => said.add('close');
  @override
  Future<void> listen(bool on) async => said.add('listen $on');
  @override
  List<String> get codecs => const ['avc1'];
  @override
  bool get wantsOne => true;
  @override
  Widget view() => picture?.call() ?? const ColoredBox(color: Color(0xFF223344), child: SizedBox.expand());
}

/// The smallest answers YouTube could give.
Map<String, Object?> player(String id, {int seconds = 600}) => {
  'responseContext': {'visitorData': 'v'},
  'playabilityStatus': {'status': 'OK'},
  'videoDetails': {
    'videoId': id,
    'title': 'Title of $id',
    'lengthSeconds': '$seconds',
    'channelId': 'UCaaaaaaaaaaaaaaaaaaaaaa',
    'author': 'A channel',
    'viewCount': '1000',
  },
  'streamingData': {
    'hlsManifestUrl': 'https://manifest.googlevideo.com/x.m3u8',
    'expiresInSeconds': '21540',
    'adaptiveFormats': <Object>[],
  },
};

Web fakeWeb(FutureOr<Object?> Function(http.Request r) answer) => Web(
  client: MockClient((r) async {
    final a = await answer(r);
    if (a is http.Response) return a;
    if (a == null) return http.Response('', 404);
    return http.Response.bytes(utf8.encode(jsonEncode(a)), 200, headers: {'content-type': 'application/json'});
  }),
);

App fakeApp(Web web, {Engine? engine, String? key}) {
  final d = Directory.systemTemp.createTempSync('yfvp_test');
  addTearDown(() {
    if (d.existsSync()) d.deleteSync(recursive: true);
  });
  final e = engine ?? FakeEngine();
  return App(
    data: Directory('${d.path}/data'),
    cache: Directory('${d.path}/cache'),
    web: web,
    engine: (_) => e,
    readKey: () async => key,
    writeKey: (_) async {},
  );
}

Future<void> loadFonts() async {
  const files = {
    'Bricolage': 'BricolageGrotesque',
    'PhosphorRegular': 'Phosphor-Regular',
    'PhosphorBold': 'Phosphor-Bold',
    'PhosphorFill': 'Phosphor-Fill',
  };
  for (final e in files.entries) {
    final b = File('packages/yf_kit/fonts/${e.value}.ttf').readAsBytesSync();
    await (FontLoader('packages/yf_kit/${e.key}')..addFont(Future.value(ByteData.sublistView(b)))).load();
  }
}
