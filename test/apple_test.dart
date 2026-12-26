import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfvp/player/apple.dart';
import 'package:yfvp/player/engine.dart';

/// What the player of iPhones is told, and when: a list never goes faster than twice, see ios/Runner/Player.swift.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('yfvp/player');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<(String, Object?)> said;
  late Completer<bool> ready;
  late AppleEngine e;

  setUp(() {
    said = [];
    ready = Completer();
    messenger.setMockMethodCallHandler(channel, (c) async {
      final a = c.arguments as Map?;
      if (c.method == 'rate') said.add(('rate', a!['to']));
      if (c.method == 'open') said.add(('open', a!['rate']));
      if (c.method == 'files') {
        said.add(('files', a!['picture']));
        return ready.future;
      }
      return null;
    });
    e = AppleEngine();
  });

  Source list({bool files = true, double rate = 1}) => Source(
    url: 'https://manifest.googlevideo.com/index.m3u8',
    rate: rate,
    files: files ? () async => (picture: 'http://127.0.0.1/v.mp4', sound: 'http://127.0.0.1/a.mp4') : null,
  );
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('up to twice nothing changes', () async {
    await e.open(list());
    await e.rate(2);
    await e.rate(1);
    await settle();
    expect(said, [('open', 1.0), ('rate', 2.0), ('rate', 1.0)]);
  });

  test('faster: twice until the files are ready, then as fast as the finger wants by then', () async {
    await e.open(list());
    await e.rate(2);
    await e.rate(2.25);
    await e.rate(2.5);
    await settle();
    expect(said.where((x) => x.$1 == 'files').length, 1);
    expect(said.where((x) => x.$1 == 'rate').last, ('rate', 2.0));
    ready.complete(true);
    await settle();
    expect(said.last, ('rate', 2.5));
    await e.rate(3);
    expect(said.last, ('rate', 3.0));
    await e.rate(1);
    await e.rate(4);
    await settle();
    expect(said.last, ('rate', 4.0));
    expect(said.where((x) => x.$1 == 'files').length, 1);
  });

  test('let go before they are ready: normal speed, nothing else', () async {
    await e.open(list());
    await e.rate(2.25);
    await settle();
    await e.rate(1);
    ready.complete(true);
    await settle();
    expect(said.last, ('rate', 1.0));
  });

  test('no files: it says that twice is the most', () async {
    await e.open(list(files: false));
    await e.rate(3);
    await settle();
    expect(e.fastest.value, 2);
    expect(said.where((x) => x.$1 == 'rate').map((x) => x.$2), everyElement(2.0));
  });

  test('another video meanwhile: the old files change nothing', () async {
    await e.open(list());
    await e.rate(2.25);
    await settle();
    await e.open(list());
    ready.complete(true);
    await settle();
    await e.rate(1.5);
    expect(said.last, ('rate', 1.5));
    expect(e.fastest.value, 4);
  });

  test('a file on the phone goes fast right away', () async {
    await e.open(const Source(url: '/var/mobile/a.mp4', rate: 3));
    await e.rate(3.5);
    expect(said, [('open', 3.0), ('rate', 3.5)]);
  });
}
