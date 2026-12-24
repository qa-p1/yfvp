import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:yfvp/core/failure.dart';
import 'package:yfvp/player/feed.dart';
import 'package:yfvp/player/hls.dart';

import 'support/fake.dart';

void main() {
  final all = Uint8List.fromList(List.generate(3500000, (i) => (i * 7 + i ~/ 251) & 255));
  final asked = <String>[];
  setUp(asked.clear);

  /// Like YouTube: a piece is fine, everything at once is not. Addresses in [old] have run out.
  http.Response answer(http.Request r, {Set<String> old = const {}}) {
    asked.add('${r.url.path} ${r.headers['Range']}');
    final m = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(r.headers['Range'] ?? '');
    if (m == null || old.contains(r.url.path)) return http.Response('', 403);
    final a = int.parse(m[1]!), b = min(int.parse(m[2]!), all.length - 1);
    return http.Response.bytes(all.sublist(a, b + 1), 206, headers: {'content-range': 'bytes $a-$b/${all.length}'});
  }

  Future<Uint8List> gather(Stream<Uint8List> s) async {
    final b = BytesBuilder();
    await s.forEach(b.add);
    return b.takeBytes();
  }

  test('a file comes in pieces and is the same file', () async {
    final f = Feed(fakeWeb(answer), 'https://y/v', agent: 'a');
    expect(await f.length(), all.length);
    expect(await gather(f.read(0, all.length - 1)), all);
    expect(await gather(f.read(3000001, 3100000)), all.sublist(3000001, 3100001));
    expect(await gather(f.read(all.length - 1, all.length - 1)), [all.last]);
    expect(asked.length, lessThan(16));
  });

  test('an address that ran out is replaced in the middle, once for everybody', () async {
    final old = <String>{};
    var renewed = 0;
    final f = Feed(
      fakeWeb((r) => answer(r, old: old)),
      'https://y/v',
      agent: 'a',
      renew: () async {
        renewed++;
        return (url: 'https://y/new', agent: 'b');
      },
    );
    final got = BytesBuilder();
    await for (final p in f.read(0, all.length - 1)) {
      got.add(p);
      old.add('/v');
    }
    expect(got.takeBytes(), all);
    expect(renewed, 1);
  });

  test('without another address it says so', () async {
    final f = Feed(
      fakeWeb((r) => answer(r, old: {'/v'})),
      'https://y/v',
      agent: 'a',
      renew: () async => null,
    );
    await expectLater(f.length(), throwsA(isA<Failure>()));
  });

  test('a player may ask for everything, jump, and leave in the middle', () async {
    final hls = LocalHls(fakeWeb(answer));
    addTearDown(hls.close);
    final u = await hls.feed(Feed(hls.web, 'https://y/v', agent: 'a', mime: 'video/webm; codecs="vp9"'));
    final c = HttpClient();
    addTearDown(() => c.close(force: true));
    Future<HttpClientResponse> get(String? range) async {
      final q = await c.getUrl(u);
      if (range != null) q.headers.set('Range', range);
      return q.close();
    }

    final whole = await get('bytes=0-');
    expect(whole.statusCode, 206);
    expect(whole.headers.value('content-range'), 'bytes 0-${all.length - 1}/${all.length}');
    expect('${whole.headers.contentType}', 'video/webm');
    expect(await gather(whole.map(Uint8List.fromList)), all);

    final jump = await get('bytes=2000000-');
    expect(await gather(jump.map(Uint8List.fromList)), all.sublist(2000000));

    asked.clear();
    await (await get('bytes=0-')).first;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((await get('bytes=5-9')).statusCode, 206);
  });
}
