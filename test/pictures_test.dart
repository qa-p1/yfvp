@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yfvp/core/web.dart';
import 'package:yfvp/data/feed.dart';
import 'package:yfvp/ui/app.dart';
import 'package:yfvp/youtube/models.dart';
import 'package:yfvp/youtube/parse.dart';

import 'support/fake.dart';

String uc(int n) => 'UC${'$n'.padLeft(22, 'a')}';

Map<String, Object?> face(String id) => {
  'metadata': {
    'channelMetadataRenderer': {
      'avatar': {
        'thumbnails': [
          {'url': 'https://yt3.googleusercontent.com/$id=s900-c-k-c0x00ffffff-no-rj', 'width': 900},
        ],
      },
    },
  },
};

/// What YouTube says about who made a video, as it was in December 2026.
Map<String, Object?> owner(String id, String name) => {
  'contents': {
    'twoColumnWatchNextResults': {
      'results': {
        'results': {
          'contents': [
            <String, Object?>{},
            {
              'videoSecondaryInfoRenderer': {
                'owner': {
                  'videoOwnerRenderer': {
                    'thumbnail': {
                      'thumbnails': [
                        {'url': 'https://yt3.ggpht.com/$id=s48-c-k-c0x00ffffff-no-rj', 'width': 48},
                        {'url': 'https://yt3.ggpht.com/$id=s176-c-k-c0x00ffffff-no-rj', 'width': 176},
                      ],
                    },
                    'title': {
                      'runs': [
                        {'text': name},
                      ],
                    },
                    'navigationEndpoint': {
                      'browseEndpoint': {'browseId': id},
                    },
                  },
                },
              },
            },
          ],
        },
      },
    },
  },
};

void main() {
  group('Shorts of a channel', () {
    Map<String, Object?> short(Map<String, Object?> overlay, {String? said}) => {
      'shortsLockupViewModel': {
        'entityId': 'shorts-shelf-item-AvaCN1e1Rdo',
        'accessibilityText': ?said,
        'overlayMetadata': {
          'primaryText': {'content': 'A themed stage'},
          ...overlay,
        },
        'thumbnailViewModel': {
          'thumbnailViewModel': {
            'image': {
              'sources': [
                {'url': 'https://i.ytimg.com/vi/AvaCN1e1Rdo/oardefault.jpg?sqp=a&rs=b', 'width': 405, 'height': 720},
                {'url': 'https://i.ytimg.com/vi/AvaCN1e1Rdo/oardefault.jpg?sqp=c&rs=d', 'width': 405, 'height': 608},
              ],
            },
          },
        },
      },
    };
    Video read(Object? o) => readPage(o).videos.single;

    test('say how often they were watched, wherever YouTube writes it', () {
      final now = read(
        short({
          'secondRow': {
            'metadataParts': [
              {
                'text': {'content': '16K views'},
              },
            ],
          },
        }),
      );
      expect(now.views, 16000);
      expect(now.short, isTrue);
      expect(
        read(
          short({
            'secondaryText': {'content': '1.2M views'},
          }),
        ).views,
        1200000,
      );
      expect(
        read(short(const {}, said: 'GTA 6, 3 views of it, 35 thousand views - play Short')).views,
        35000,
        reason: 'the one that is read aloud, not a number out of the title',
      );
      expect(read(short(const {})).views, isNull);
    });

    test('bring their own upright picture', () {
      final v = read(short(const {}));
      expect(v.thumbTall, 'https://i.ytimg.com/vi/AvaCN1e1Rdo/oardefault.jpg?sqp=a&rs=b');
      expect(v.copyWith(views: 3).thumbTall, v.thumbTall);
    });
  });

  group('the pictures of channels', () {
    late App app;
    late List<String> asked;

    /// Answers when it is told to, so a test sees how many are asked at the same time.
    late List<Completer<void>> held;
    late bool hold;
    late http.Response? Function(String id) say;

    setUp(() {
      asked = [];
      held = [];
      hold = false;
      say = (_) => null;
      app = fakeApp(
        Web(
          client: MockClient((r) async {
            final b = jsonDecode(r.body) as Map<String, Object?>;
            final id = '${b['browseId'] ?? b['videoId']}';
            asked.add(id);
            if (hold) {
              final c = Completer<void>();
              held.add(c);
              await c.future;
            }
            return say(id) ??
                http.Response(jsonEncode(r.url.path.endsWith('/next') ? owner(uc(9), 'IGN') : face(id)), 200);
          }),
        ),
      );
      addTearDown(() => app.faces.dispose());
    });

    Future<void> settle([int ms = 60]) => Future<void>.delayed(Duration(milliseconds: ms));

    test('several are asked for at once, those on the screen last first', () async {
      hold = true;
      for (var i = 0; i < 12; i++) {
        expect(app.faces.of(uc(i)), isNull);
      }
      await settle();
      expect(asked, hasLength(6));
      expect(asked.first, uc(11));
      hold = false;
      for (final c in held) {
        c.complete();
      }
      await settle();
      expect(asked, hasLength(12));
      expect(app.faces.of(uc(0)), 'https://yt3.googleusercontent.com/${uc(0)}=s176-c-k-c0x00ffffff-no-rj');
      expect(asked, hasLength(12), reason: 'what is known is not asked again');
    });

    test('one that is gone does not take the others with it', () async {
      say = (id) => id == uc(3) ? http.Response('{"error":{"code":404}}', 404) : null;
      for (var i = 0; i < 9; i++) {
        app.faces.of(uc(i));
      }
      await settle();
      for (var i = 0; i < 9; i++) {
        expect(app.faces.of(uc(i)), i == 3 ? isNull : isNotNull, reason: '$i');
      }
      expect(asked.where((x) => x == uc(3)), hasLength(1));
    });

    test('an answer nobody expected does not stop the work', () async {
      say = (id) => id.startsWith('UC') && id != uc(20) ? http.Response('[]', 200) : null;
      for (var i = 0; i < 8; i++) {
        app.faces.of(uc(i));
      }
      await settle();
      app.faces.of(uc(20));
      await settle();
      expect(app.faces.of(uc(20)), isNotNull);
    });

    test('after a break YouTube asked for, they come without a new start', () async {
      say = (_) => http.Response('Sorry...', 429);
      app.faces.of(uc(1));
      await settle();
      expect(app.faces.of(uc(1)), isNull);
      say = (_) => null;
      app.tube.restUntil = null;
      app.faces.again();
      await settle();
      expect(app.faces.of(uc(1)), isNotNull);
    });

    test('a list without the channel still finds who made it', () async {
      const v = Video(id: 'yWZjGpmnVic', title: 'GTA 6', channel: 'IGN');
      expect(app.faces.owner(v), isNull);
      expect(app.faces.face(v), isNull);
      await settle();
      expect(app.faces.owner(v), uc(9));
      expect(app.faces.face(v), 'https://yt3.ggpht.com/${uc(9)}=s176-c-k-c0x00ffffff-no-rj');
      expect(asked, ['yWZjGpmnVic'], reason: 'one question brings both');
      expect((await app.faces.find(v)).id, uc(9));
      expect(asked, hasLength(1));
      // Another one of that name shows the same picture, but who made it is only said when it is sure.
      const w = Video(id: 'zWZjGpmnVic', title: 'GTA 7', channel: 'IGN');
      expect(app.faces.face(w), app.faces.face(v));
      await settle();
      expect(asked, hasLength(1));
      expect(app.faces.owner(w), isNull);
      expect((await app.faces.find(w)).id, uc(9));
      expect(asked, hasLength(2));
    });

    test('a picture that other lists bring is kept in one size', () async {
      app.faces.learn(uc(1), 'https://yt3.ggpht.com/x=s68-c-k-c0x00ffffff-no-rj');
      expect(app.faces.of(uc(1)), 'https://yt3.ggpht.com/x=s176-c-k-c0x00ffffff-no-rj');
      expect(asked, isEmpty);
    });

    test('a picture that is gone from the internet is looked for again, once', () async {
      const old = 'https://yt3.ggpht.com/old=s176-c-k';
      app.faces.learn(uc(1), old);
      app.faces.gone(uc(1), old);
      expect(app.faces.of(uc(1)), isNull);
      await settle();
      final now = app.faces.of(uc(1));
      expect(now, contains(uc(1)));
      app.faces.gone(uc(1), now!);
      app.faces.of(uc(1));
      await settle();
      expect(asked, hasLength(1));
    });
  });

  group('pictures', () {
    late App app;
    late int asked;
    setUp(() {
      asked = 0;
      app = fakeApp(fakeWeb((_) => null));
      addTearDown(() => app.faces.dispose());
      app.pictures.outside = (_) async {
        asked++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return http.Response.bytes([1, 2, 3], 200);
      };
    });

    test('two who want the same picture ask once', () async {
      final l = await Future.wait([for (var i = 0; i < 4; i++) app.pictures.get('https://i.ytimg.com/a.jpg')]);
      expect(l.map((b) => b.length), everyElement(3));
      expect(asked, 1);
    });

    test('are kept whole or not at all, and a broken one is loaded again', () async {
      const u = 'https://i.ytimg.com/a.jpg';
      await app.pictures.get(u);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final files = app.pictures.dir.listSync().whereType<File>().toList();
      expect(files, hasLength(1));
      expect(files.single.path, isNot(endsWith('.new')));
      await app.pictures.get(u);
      expect(asked, 1);
      files.single.writeAsBytesSync(const []);
      await app.pictures.get(u);
      expect(asked, 2);
      await app.pictures.forget(u);
      await app.pictures.get(u);
      expect(asked, 3);
    });
  });

  group('the signed-in feed', () {
    Map<String, Object?> tile(String id, String title) => {
      'tileRenderer': {
        'contentType': 'TILE_CONTENT_TYPE_VIDEO',
        'contentId': id,
        'metadata': {
          'tileMetadataRenderer': {
            'title': {'simpleText': title},
            'lines': <Object>[],
          },
        },
      },
    };

    test('keeps the names of its rows, and is there at the next start until somebody signs out', () async {
      final d = Directory.systemTemp.createTempSync('yfvp_feed');
      addTearDown(() => d.deleteSync(recursive: true));
      App make() {
        final a = App(
          data: Directory('${d.path}/data'),
          cache: Directory('${d.path}/cache'),
          web: fakeWeb((r) => null),
          engine: (_) => FakeEngine(),
          readKey: () async => null,
          writeKey: (_) async {},
        );
        addTearDown(() => a.faces.dispose());
        return a;
      }

      final p = readTv({
        'contents': {
          'sectionListRenderer': {
            'contents': [
              {
                'shelfRenderer': {
                  'title': {'simpleText': 'Gaming'},
                  'content': [tile('aaaaaaaaaaa', 'One'), tile('bbbbbbbbbbb', 'Two')],
                },
              },
            ],
          },
        },
      });
      expect(p.shelves.single.title, 'Gaming');
      final a = make();
      a.feeds.put(FeedKind.mine, p);
      await a.store.flush();
      final b = make(), f = b.feeds.lists[FeedKind.mine]!;
      expect(f.videos.map((v) => v.id), ['aaaaaaaaaaa', 'bbbbbbbbbbb']);
      expect(f.shelves['Gaming'], {'aaaaaaaaaaa', 'bbbbbbbbbbb'});
      expect(f.old, isFalse, reason: 'minutes old, so nobody is asked again');
      b.feeds.leave();
      await b.store.flush();
      expect(make().feeds.lists[FeedKind.mine]!.videos, isEmpty);
    });
  });
}
