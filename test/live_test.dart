// Asks the real YouTube. Only with YFVP_LIVE=1, because it is not reachable from everywhere.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show Request, StreamedResponse;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:yfvp/core/web.dart';
import 'package:yfvp/youtube/models.dart' show Video;

import 'support/fake.dart';

void main() {
  test('live: a video is saved and plays from the disk', skip: Platform.environment['YFVP_LIVE'] == null, () async {
    HttpOverrides.global = null;
    final ctx = SecurityContext(withTrustedRoots: true)..setTrustedCertificates(Platform.environment['SSL_CERT_FILE']!);
    var refuse = false;
    final real = IOClient(HttpClient(context: ctx));
    final app = fakeApp(
      Web(
        client: MockClient.streaming((r, body) async {
          final range = r.headers['Range'];
          if (refuse && range != null && !range.startsWith('bytes=0-')) {
            return StreamedResponse(const Stream.empty(), 403);
          }
          final q = Request(r.method, r.url)
            ..headers.addAll(r.headers)
            ..bodyBytes = await body.toBytes();
          return real.send(q);
        }),
      ),
    );
    final face = await app.yt.face('UCsXVk37bltHxD1rDPwtNM8Q');
    expect(face, contains('=s176-'));
    final c = (await app.yt.channel('UCsXVk37bltHxD1rDPwtNM8Q')).channel;
    final hits = await app.yt.searchIn(c, 'sun');
    stdout.writeln('${c.name} ${c.banner?.substring(0, 40)} ${hits.videos.take(3).map((v) => v.title)}');
    final live = await app.yt.search('live', live: true);
    stdout.writeln(live.videos.take(4).map((v) => '${v.live} ${v.title}'));
    expect(live.videos.where((v) => v.live), isNotEmpty);
    const v = Video(id: 'dQw4w9WgXcQ', title: 'x');
    stdout.writeln(await app.saver.offers(v));
    Future<void> play(String what) async {
      final s = app.lib.saved[v.id];
      final l = app.lib.saved[v.id]!;
      stdout.writeln(
        '$what: trouble ${app.saver.trouble.map((k, f) => MapEntry(k, '${f.say} / ${f.why}'))}, folder ${s?.folder}, ${l.bytes} bytes, ${(await app.saver.words(v.id)).length} lines',
      );
      final u = l.folder ? await app.hls.openFolder(app.saver.folder(v.id)) : await app.hls.open(l.picture, l.sound!);
      final r = await Process.run('ffmpeg', ['-v', 'error', '-stats', '-i', '$u', '-f', 'null', '-']);
      stdout.writeln('  ${r.exitCode} ${'${r.stderr}'.trim().split('\r').last}');
      expect(r.exitCode, 0);
      expect('${r.stderr}', contains('00:03:3'));
    }

    Future<void> get(int h) async {
      app.saver.save(v, h);
      while (app.saver.part.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }

    await get(0);
    await play('sound');
    await app.saver.remove(v.id);
    expect(app.saver.dir.listSync(), isEmpty);
    await get(360);
    await play('360p');
    await app.saver.remove(v.id);
    // Files that YouTube refuses in the middle.
    refuse = true;
    await get(480);
    await play('480p in pieces');
    refuse = false;
    // Taller than files can be on an iPhone.
    await app.saver.remove(v.id);
  }, timeout: const Timeout(Duration(seconds: 100)));
}
