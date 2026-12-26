@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yfvp/core/failure.dart';
import 'package:yfvp/core/store.dart';
import 'package:yfvp/core/web.dart';
import 'package:yfvp/data/feed.dart';
import 'package:yfvp/data/library.dart';
import 'package:yfvp/youtube/models.dart';

import 'support/fake.dart';

void main() {
  late Directory d;
  setUp(() => d = Directory.systemTemp.createTempSync('yfvp_keep'));
  tearDown(() => d.existsSync() ? d.deleteSync(recursive: true) : null);

  const half = Video(id: 'aaaaaaaaaaa', title: 'Half', seconds: 100);

  group('what is written while a video plays', () {
    test('is only the small file, and nothing of it gets lost', () async {
      final store = Store(d), lib = Library(store)..watched(half, 10, 0, quiet: false);
      await store.flush();
      final big = File('${d.path}/history.json'), was = big.readAsStringSync();
      lib.watched(half, 50, 5);
      await store.flush();
      expect(big.readAsStringSync(), was);
      final again = Library(Store(d));
      expect(again.seen[half.id]!.pos, 50);
      expect(again.today, 5);
    });

    test('goes into the large files when the video stops', () async {
      final store = Store(d);
      Library(store)
        ..watched(half, 50, 5)
        ..settle();
      await store.flush();
      expect(File('${d.path}/history.json').readAsStringSync(), contains('"pos":50'));
      expect(File('${d.path}/now.json').readAsStringSync(), 'null');
    });

    test('does not bring back what was forgotten', () async {
      final store = Store(d);
      Library(store)
        ..watched(half, 50, 5)
        ..forgetSeen(half.id);
      await store.flush();
      expect(Library(Store(d)).seen, isEmpty);
    });
  });

  test('a device that was full once still saves afterwards', () async {
    final store = Store(Directory('${d.path}/in'));
    // A file where the folder has to be: every write fails.
    final wall = File('${d.path}/in')..writeAsStringSync('');
    store.write('one', () => 1);
    await store.flush();
    wall.deleteSync();
    store.write('two', () => 2);
    await store.flush();
    expect((store.read('one'), store.read('two')), (1, 2));
  });

  testWidgets('a connection that never answers ends with a sentence', (t) async {
    final web = Web(client: MockClient((_) => Completer<http.Response>().future));
    Object? broken;
    unawaited(
      web.send('GET', Uri.https('example.com'), tries: 1).then<void>((_) {}, onError: (Object e) => broken = e),
    );
    await t.pump(const Duration(seconds: 16));
    expect(broken, isA<Failure>().having((f) => f.kind, 'kind', Trouble.offline));
  });

  test('a very large answer is read as well as a small one', () async {
    final all = {
      for (var i = 0; i < 20000; i++) 'k$i': [i, 'ü'],
    };
    final web = fakeWeb((_) => all);
    expect(await web.postJson(Uri.https('example.com'), {}), jsonDecode(jsonEncode(all)));
  });

  test('channels that were asked a minute ago are not asked again when the app starts', () async {
    var asked = 0;
    final web = fakeWeb((r) {
      asked++;
      return http.Response('<feed></feed>', 200);
    });
    final a = fakeApp(web)..lib.follows.add(const Channel(id: 'UCaaaaaaaaaaaaaaaaaaaaaa', name: 'One'));
    await a.feeds.load(FeedKind.following);
    expect(asked, 1);
    await a.store.flush();
    final b = Feeds(a.yt, a.account, a.lib, a.store);
    await b.load(FeedKind.following);
    expect(asked, 1);
    a.lib.follows.add(const Channel(id: 'UCbbbbbbbbbbbbbbbbbbbbbb', name: 'Two'));
    await b.load(FeedKind.following);
    expect(asked, 3, reason: 'somebody new is followed');
  });
}
