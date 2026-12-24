@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfvp/core/failure.dart';
import 'package:yfvp/core/say.dart';
import 'package:yfvp/data/bring.dart';
import 'package:yfvp/data/rules.dart';
import 'package:yfvp/player/hls.dart';
import 'package:yfvp/ui/app.dart';
import 'package:yfvp/youtube/links.dart';
import 'package:yfvp/youtube/models.dart';

import 'support/fake.dart';

const uc = 'UCsXVk37bltHxD1rDPwtNM8Q', uc2 = 'UCXuqSBlHAE6Xw-yeJA0Tunw';

/// Where the `sidx` box is, the way YouTube says it for its own files.
((int, int), (int, int)) ranges(File f) {
  final b = f.readAsBytesSync(), d = ByteData.sublistView(b);
  for (var p = 0; p < b.length;) {
    final n = d.getUint32(p);
    if (String.fromCharCodes(b, p + 4, p + 8) == 'sidx') return ((0, p - 1), (p, p + n - 1));
    p += n;
  }
  throw StateError('no sidx');
}

void main() {
  final ffmpeg = Process.runSync('which', ['ffmpeg']).exitCode == 0;

  test(
    'two files become one stream that a player plays to its end',
    skip: ffmpeg ? null : 'ffmpeg is not here',
    () async {
      final d = Directory.systemTemp.createTempSync('yfvp_hls');
      addTearDown(() => d.deleteSync(recursive: true));
      Future<void> make(List<String> a) async {
        final r = await Process.run('ffmpeg', ['-v', 'error', '-y', ...a]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
      }

      final v = File('${d.path}/v.mp4'), a = File('${d.path}/a.mp4');
      await make([
        '-f',
        'lavfi',
        '-i',
        'testsrc2=s=320x180:r=30:d=8',
        '-c:v',
        'libx264',
        '-g',
        '60',
        '-preset',
        'ultrafast',
        '-pix_fmt',
        'yuv420p',
        '-movflags',
        '+dash+global_sidx+frag_keyframe',
        v.path,
      ]);
      await make([
        '-f',
        'lavfi',
        '-i',
        'sine=440:d=8',
        '-c:a',
        'aac',
        '-movflags',
        '+dash+global_sidx',
        '-frag_duration',
        '2000000',
        a.path,
      ]);
      Format f(File x, String mime, String codec) {
        final (init, index) = ranges(x);
        return Format(
          itag: 1,
          url: x.uri.toString(),
          mime: mime,
          codec: codec,
          width: 320,
          height: 180,
          fps: 30,
          bitrate: 200000,
          init: init,
          index: index,
        );
      }

      final hls = LocalHls(fakeWeb((_) => null));
      addTearDown(hls.close);
      final u = await hls.open(f(v, 'video/mp4', 'avc1.42C00D'), f(a, 'audio/mp4', 'mp4a.40.2'));
      expect(u, isNotNull);
      final r = await Process.run(
        'ffmpeg',
        ['-v', 'error', '-nostats', '-progress', '-', '-i', '$u', '-map', '0:v', '-map', '0:a', '-f', 'null', '-'],
        environment: {'no_proxy': '127.0.0.1', 'http_proxy': ''},
      );
      expect(r.stderr, isEmpty);
      final frames = RegExp(r'frame=(\d+)').allMatches('${r.stdout}').last[1];
      expect(int.parse(frames!), closeTo(240, 2));
      // Only somebody who knows the long key gets anything.
      final no = await HttpClient().getUrl(u!.replace(path: '/all.m3u8')).then((q) => q.close());
      expect(no.statusCode, 404);
    },
  );

  test('links of every kind', () {
    void video(String s, String id, [double at = 0]) =>
        expect(Goal.of(s), isA<ToVideo>().having((g) => g.id, 'id', id).having((g) => g.at, 'at', at));
    video('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1m5s', 'dQw4w9WgXcQ', 65);
    video('look https://youtu.be/dQw4w9WgXcQ?si=abc&t=42 nice', 'dQw4w9WgXcQ', 42);
    video('youtube.com/shorts/dQw4w9WgXcQ', 'dQw4w9WgXcQ');
    video('https://m.youtube.com/live/dQw4w9WgXcQ?feature=share', 'dQw4w9WgXcQ');
    video('https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RDAMVM', 'dQw4w9WgXcQ');
    expect(Goal.of('https://www.youtube.com/channel/$uc'), isA<ToChannel>());
    expect(Goal.of('https://www.youtube.com/@kurzgesagt/videos'), isA<ToName>());
    expect(Goal.of('https://www.youtube.com/playlist?list=PLFs4vir_WsTyY31efyHdmV7gYoR-qINkE'), isA<ToList>());
    expect(Goal.of('how to cook rice'), isNull);
  });

  test('loud titles', () {
    expect(calm('STOP doing THIS!!! 😱'), 'Stop doing this');
    expect(calm('NASA lands on the moon'), 'NASA lands on the moon');
    expect(calm('A quiet title'), 'A quiet title');
    expect(calm('😱😱'), '😱😱');
  });

  test('rules hide, and say how many', () {
    final app = fakeApp(fakeWeb((_) => null)), lib = app.lib;
    lib.set(
      (s) => s
        ..noShorts = true
        ..noMembers = true,
    );
    lib.words.add('cat');
    const a = Video(id: 'aaaaaaaaaaa', title: 'My CAT sleeps'),
        b = Video(id: 'bbbbbbbbbbb', title: 'Education matters'),
        c = Video(id: 'ccccccccccc', title: 'x', short: true);
    final r = app.rules.sift([a, b, c]);
    expect(r.show, [b]);
    expect(r.hidden, {Hidden.word: 1, Hidden.shorts: 1});
    expect(Rules.say(r.hidden), '1 with a word you hide, 1 Short');
  });

  test('the next start finds everything again', () async {
    final d = Directory.systemTemp.createTempSync('yfvp_twice');
    addTearDown(() => d.deleteSync(recursive: true));
    App make() => App(
      data: Directory('${d.path}/data'),
      cache: Directory('${d.path}/cache'),
      web: fakeWeb((_) => null),
      engine: (_) => FakeEngine(),
      readKey: () async => null,
      writeKey: (_) async {},
    );
    final one = make();
    one.lib
      ..set(
        (s) => s
          ..welcomed = true
          ..dayLimit = 60
          ..look = 'dark',
      )
      ..follow(const Channel(id: uc, name: 'One'), true)
      ..watched(const Video(id: 'aaaaaaaaaaa', title: 'Half', seconds: 100), 50, 5);
    await one.store.flush();
    final two = make();
    expect(two.lib.settings.welcomed, isTrue);
    expect(two.lib.settings.dayLimit, 60);
    expect(two.lib.settings.breakEvery, isNull);
    expect(two.lib.settings.look, 'dark');
    expect(two.lib.follows.single.name, 'One');
    expect(two.lib.seen['aaaaaaaaaaa']!.part, 0.5);
  });

  test('files of other apps', () {
    Uint8List t(String s) => utf8.encode(s);
    final np = bring(
      'newpipe_subscriptions.json',
      t(
        jsonEncode({
          'app_version': '0.27',
          'subscriptions': [
            {'service_id': 0, 'url': 'https://www.youtube.com/channel/$uc', 'name': 'One'},
          ],
        }),
      ),
    );
    expect(np.follows.values.single.name, 'One');
    final csv =
        'Channel Id,Channel Url,Channel Title\n$uc,http://www.youtube.com/channel/$uc,"One, really"\n$uc2,http://www.youtube.com/channel/$uc2,Two\n';
    final zip = ZipEncoder().encodeBytes(
      Archive()
        ..addFile(ArchiveFile.bytes('Takeout/YouTube and YouTube Music/subscriptions/subscriptions.csv', t(csv))),
    );
    final y = bring('takeout.zip', zip);
    expect(y.follows.values.map((c) => c.name), ['One, really', 'Two']);
    final opml = bring(
      'subs.opml',
      t(
        '<opml><body><outline title="One" xmlUrl="https://www.youtube.com/feeds/videos.xml?channel_id=$uc"/></body></opml>',
      ),
    );
    expect(opml.follows.values.single.id, uc);
    expect(() => bring('photo.json', t('{"a":1}')), throwsA(isA<Failure>()));
  });

  test('everything goes out and comes back, and the key does not', () {
    final app = fakeApp(fakeWeb((_) => null), key: 'secret-key'), lib = app.lib;
    lib.follow(const Channel(id: uc, name: 'One'), true);
    lib.words.add('prank');
    final text = jsonEncode(lib.everything());
    expect(text, isNot(contains('secret-key')));
    final b = bring('yfvp.json', utf8.encode(text));
    final two = fakeApp(fakeWeb((_) => null));
    two.lib.takeEverything(b.toYfvp(), withSettings: true);
    expect(two.lib.follows.single.name, 'One');
    expect(two.lib.words, contains('prank'));
  });
}
