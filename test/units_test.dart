@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:yfvp/core/store.dart';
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

  test('the right kind out of the list of a video', () {
    const list = '''#EXTM3U
#EXT-X-MEDIA:URI="https://a/low",TYPE=AUDIO,GROUP-ID="233",NAME="Default",DEFAULT=YES,AUTOSELECT=YES
#EXT-X-MEDIA:URI="https://a/dub",TYPE=AUDIO,GROUP-ID="234",LANGUAGE="de",NAME="German",DEFAULT=YES
#EXT-X-MEDIA:URI="https://a/own",TYPE=AUDIO,GROUP-ID="234",LANGUAGE="en",NAME="English original",DEFAULT=NO
#EXT-X-STREAM-INF:BANDWIDTH=300,CODECS="avc1.4D4015,mp4a.40.5",RESOLUTION=426x240,AUDIO="233"
https://v/240
#EXT-X-STREAM-INF:BANDWIDTH=4000,CODECS="avc1.640028,mp4a.40.2",RESOLUTION=1920x1080,AUDIO="234"
https://v/1080
#EXT-X-STREAM-INF:BANDWIDTH=2000,CODECS="vp09.00.40.08,mp4a.40.2",RESOLUTION=1920x1080,AUDIO="234"
https://v/1080v
#EXT-X-STREAM-INF:BANDWIDTH=9000,CODECS="vp09.00.50.08,mp4a.40.2",RESOLUTION=3840x2160,AUDIO="234"
https://v/4k
''';
    expect(pickHls(list, 1080)!.picture, 'https://v/1080');
    expect(pickHls(list, 1080)!.sound, 'https://a/own');
    expect(pickHls(list, 2160)!.picture, 'https://v/4k');
    expect(pickHls(list, 100)!.picture, 'https://v/240');
    expect(pickHls(list, 0)!.sound, 'https://a/own');
    final home = atHome('#EXTM3U\n#EXT-X-MAP:URI="https://x/init"\n#EXTINF:5,\nhttps://x/1\n#EXT-X-ENDLIST\n', 'v');
    expect(home.pieces.map((p) => p.name), ['v0.mp4', 'v1.mp4']);
    expect(home.text, isNot(contains('https')));
  });

  test('a download goes on where it stopped, says what is wrong, and leaves nothing behind', () async {
    final all = List.generate(3 << 20, (i) => i % 251);
    var refuse = true, asked = 0;
    Map<String, Object?> f(int itag, String mime, int n) => {
      'itag': itag,
      'url': 'https://r.googlevideo.com/$itag',
      'mimeType': mime,
      'contentLength': '$n',
      if (mime.startsWith('video')) ...{'width': 640, 'height': 360},
      'initRange': {'start': '0', 'end': '9'},
      'indexRange': {'start': '10', 'end': '19'},
    };
    final said = <String>[];
    final app = fakeApp(
      fakeWeb((r) {
        if (r.url.path.endsWith('/player')) {
          final j = player(r.url.queryParameters['id']!);
          j['streamingData'] = {
            'expiresInSeconds': '21540',
            'adaptiveFormats': [
              f(134, 'video/mp4; codecs="avc1.4D401E"', all.length),
              f(140, 'audio/mp4; codecs="mp4a.40.2"', 1000),
            ],
          };
          return j;
        }
        if (r.url.host.startsWith('r.')) {
          final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(r.headers['Range']!)!;
          final a = int.parse(m[1]!), b = int.parse(m[2]!);
          if (r.url.path == '/134') {
            asked++;
            if (refuse && a > 0) return http.Response('', 403);
          }
          return http.Response.bytes(all.sublist(a, b + 1), 206);
        }
        return {'a': 1};
      }),
    );
    app.ctl.note.addListener(() => said.add(app.ctl.note.value?.text ?? ''));
    const v = Video(id: 'abcdefghijk', title: 'T');
    Future<void> rest() async {
      while (app.saver.part.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    expect(await app.saver.offers(v), [(height: 360, bytes: all.length + 1000), (height: 0, bytes: 1000)]);
    app.saver.save(v, 360);
    await rest();
    expect(app.lib.saved[v.id]!.done, isFalse);
    expect(said.last, contains('stopped'));
    refuse = false;
    asked = 0;
    app.saver.again(v.id);
    await rest();
    expect(app.lib.saved[v.id]!.done, isTrue);
    expect(asked, lessThan(3), reason: 'the first piece was there already');
    expect(File('${app.saver.dir.path}/${v.id}.v.mp4').readAsBytesSync(), all);
    expect(said.last, contains('Downloaded'));
    await app.saver.remove(v.id);
    expect(app.saver.dir.listSync(), isEmpty);
    app.ctl.dispose();
  });

  test('a save that fails once is not the last one', () async {
    final d = Directory.systemTemp.createTempSync('yfvp_store');
    addTearDown(() => d.deleteSync(recursive: true));
    // Something stands where the folder should be, as good as a phone without room.
    final block = File('${d.path}/data')..writeAsStringSync('');
    final s = Store(Directory(block.path));
    s.write('a', () => {'n': 1});
    await s.flush();
    block.deleteSync();
    s.write('b', () => {'n': 2});
    await s.flush();
    expect(s.read('a'), {'n': 1});
    expect(s.read('b'), {'n': 2});
  });
}
