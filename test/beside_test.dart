import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfvp/main.dart';
import 'package:yfvp/pages/watch.dart';
import 'package:yfvp/player/ctl.dart';
import 'package:yfvp/ui/app.dart';
import 'package:yfvp/ui/stage.dart';
import 'package:yfvp/ui/talk.dart';
import 'package:yfvp/youtube/models.dart';

import 'support/fake.dart';

const id = 'abcdefghijk';
const board = 'https://i.ytimg.com/sb/$id/storyboard3_L\$L/\$N.jpg?sqp=a|80#45#100#10#10#6000#M\$M#rs\$x';

Map<String, Object?> comment(String key, String text, {int replies = 0, String? token}) => {
  'commentThreadRenderer': {
    'commentViewModel': {
      'commentViewModel': {'commentKey': key},
    },
    if (token != null) 'replies': more(token),
  },
};
Map<String, Object?> more(String token) => {
  'continuationItemRenderer': {
    'continuationCommand': {'token': token},
  },
};
Map<String, Object?> talk(List<(String, String, int, String?)> l, {String? next, bool header = false}) => {
  'onResponseReceivedEndpoints': [
    if (header)
      {
        'reloadContinuationItemsCommand': {
          'continuationItems': [
            {
              'commentsHeaderRenderer': {
                'subMenuItems': [
                  {
                    'continuationCommand': {'token': 'top'},
                  },
                  {
                    'continuationCommand': {'token': 'new'},
                  },
                ],
              },
            },
          ],
        },
      },
    {
      'appendContinuationItemsAction': {
        'continuationItems': [
          for (final (k, t, n, token) in l) comment(k, t, replies: n, token: token),
          if (next != null) more(next),
        ],
      },
    },
  ],
  'frameworkUpdates': {
    'mutations': [
      for (final (k, t, n, _) in l)
        {
          'payload': {
            'commentEntityPayload': {
              'key': k,
              'properties': {
                'commentId': k,
                'content': {'content': t},
              },
              'author': {'displayName': '@by $k'},
              'toolbar': {'replyCount': '$n'},
            },
          },
        },
    ],
  },
};

/// The page of a video, with where its comments are.
final about = {
  'contents': {
    'twoColumnWatchNextResults': {
      'results': {
        'results': {
          'contents': [
            {
              'videoPrimaryInfoRenderer': {
                'title': {'simpleText': 'A video'},
              },
            },
            {
              'videoSecondaryInfoRenderer': {
                'attributedDescription': {'content': '0:00 The start\n2:00 The middle\n8:00 The end'},
              },
            },
            {
              'itemSectionRenderer': {
                'sectionIdentifier': 'comment-item-section',
                'contents': [more('top')],
              },
            },
          ],
        },
      },
      'secondaryResults': {
        'results': [
          {
            'compactVideoRenderer': {
              'videoId': 'other000001',
              'title': {'simpleText': 'Another one'},
            },
          },
          more('beside'),
        ],
      },
    },
  },
};

void main() {
  late FakeEngine e;
  late App app;
  late List<String> asked;
  Map<String, Object?> Function(String token)? answer;

  Future<void> rest(WidgetTester t, [int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> start(WidgetTester t, {Size size = const Size(844, 390)}) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    asked = [];
    e = FakeEngine();
    app = fakeApp(
      fakeWeb((r) {
        if (r.url.path.endsWith('/player')) {
          return {
            ...player(r.url.queryParameters['id']!),
            'storyboards': {
              'playerStoryboardSpecRenderer': {'spec': board},
            },
          };
        }
        if (!r.url.path.endsWith('/next')) return r.url.path.startsWith('/youtubei') ? {'a': 1} : null;
        final token = RegExp('"continuation":"([^"]+)"').firstMatch(r.body)?[1];
        if (token == null) return about;
        asked.add(token);
        return answer?.call(token) ?? talk([('one', 'First', 12, 'r1'), ('two', 'Second', 0, null)], header: true);
      }),
      engine: e,
    );
    app.pictures.outside = (_) async => http.Response('', 503);
    app.lib.set((s) => s.welcomed = true);
    await t.pumpWidget(Yfvp(app));
    await app.ctl.open(const Video(id: id, title: 'A video', seconds: 600));
    await rest(t);
    expect(app.ctl.failure, isNull);
    expect(app.ctl.chapters, hasLength(3));
  }

  Future<void> stop(WidgetTester t) async {
    expect(t.takeException(), isNull);
    app.ctl.dispose();
    app.faces.dispose();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 60));
  }

  Future<void> wake(WidgetTester t) async {
    await t.tapAt(t.getCenter(find.byType(Stage)));
    await rest(t, 4);
  }

  testWidgets('the name of the chapter opens the chapters beside the video, and one of them jumps', (t) async {
    await start(t);
    app.ctl.setFull(true);
    e.at.value = 130;
    await rest(t);
    await wake(t);
    await t.tap(find.descendant(of: find.byType(Stage), matching: find.text('The middle')));
    await rest(t);
    expect(find.byType(BesidePanel), findsOneWidget);
    final stage = t.getRect(find.byType(Stage)), panel = t.getRect(find.byType(BesidePanel));
    expect(stage.right, closeTo(panel.left, 1), reason: 'the video makes room, and nothing lies over it');
    expect(stage.left, 0);
    expect(panel.right, 844);
    await t.tap(find.descendant(of: find.byType(BesidePanel), matching: find.text('The end')));
    await t.pump();
    expect(e.at.value, 480);
    await t.tap(find.descendant(of: find.byType(BesidePanel), matching: find.byIcon(Ph.x)));
    await rest(t);
    expect(find.byType(BesidePanel), findsNothing);
    expect(t.getSize(find.byType(Stage)), const Size(844, 390));
    await stop(t);
  });

  testWidgets('a swipe up on the whole screen opens it, a swipe to the side closes it', (t) async {
    await start(t);
    app.ctl.setFull(true);
    await rest(t);
    await t.fling(find.byType(Stage), const Offset(0, -120), 900);
    await rest(t);
    expect(app.ctl.beside, Beside.parts);
    expect(app.ctl.full, isTrue);
    await t.fling(find.text('The start').last, const Offset(200, 0), 1200);
    await rest(t);
    expect(app.ctl.beside, isNull);
    await stop(t);
  });

  testWidgets('on an upright whole screen it stands below the video', (t) async {
    await start(t, size: const Size(390, 844));
    app.ctl.setFull(true);
    await rest(t);
    app.ctl.lookAt(Beside.about);
    await rest(t);
    final stage = t.getRect(find.byType(Stage)), panel = t.getRect(find.byType(BesidePanel));
    expect(stage.bottom, closeTo(panel.top, 1));
    expect((panel.left, panel.right, panel.bottom), (0, 390, 844));
    expect(find.descendant(of: find.byType(BesidePanel), matching: find.byIcon(Ph.thumbsUp)), findsWidgets);
    await stop(t);
  });

  testWidgets('leaving the whole screen puts it away', (t) async {
    await start(t);
    app.ctl.setFull(true);
    await rest(t);
    app.ctl.lookAt(Beside.next);
    await rest(t);
    expect(find.text('Another one'), findsWidgets);
    app.ctl.setFull(false);
    await rest(t);
    expect(find.byType(BesidePanel), findsNothing);
    await stop(t);
  });

  testWidgets('on the page the name of the chapter leads to the parts below', (t) async {
    await start(t, size: const Size(390, 844));
    e.at.value = 130;
    await wake(t);
    await rest(t);
    app.ctl.lookAt(Beside.parts);
    await rest(t);
    expect(find.byType(PartsList), findsOneWidget);
    expect(find.text('6:00 long'), findsOneWidget);
    await stop(t);
  });

  testWidgets('comments are asked for once, also when somebody looks at something else', (t) async {
    await start(t, size: const Size(390, 844));
    await rest(t);
    expect(find.byType(TalkList), findsOneWidget);
    expect(asked.where((x) => x == 'top'), hasLength(1));
    for (final b in [Beside.parts, Beside.comments, Beside.words, Beside.comments]) {
      app.ctl.lookAt(b);
      await rest(t, 3);
    }
    expect(asked.where((x) => x == 'top'), hasLength(1));
    expect(app.talks.of(id).all, hasLength(2));
    await stop(t);
  });

  testWidgets('all replies can be read, page by page, and are asked for once', (t) async {
    answer = (token) => switch (token) {
      'r1' => talk([('a', 'Reply one', 0, null)], next: 'r2'),
      'r2' => talk([('b', 'Reply two', 0, null)]),
      _ => talk([('one', 'First', 2, 'r1')], header: true),
    };
    addTearDown(() => answer = null);
    await start(t, size: const Size(390, 2400));
    await t.tap(find.text('2 replies'));
    await rest(t, 3);
    expect(find.text('Reply one'), findsOneWidget);
    await t.tap(find.text('More replies'));
    await rest(t, 3);
    expect(find.text('Reply two'), findsOneWidget);
    expect(find.text('More replies'), findsNothing);
    await t.tap(find.text('Hide the replies'));
    await rest(t, 3);
    await t.tap(find.text('2 replies'));
    await rest(t, 3);
    expect(find.text('Reply two'), findsOneWidget);
    expect(asked.where((x) => x.startsWith('r')), ['r1', 'r2']);
    await stop(t);
  });

  testWidgets('what is beside a video goes on, and its end is an end', (t) async {
    answer = (token) => token == 'beside'
        ? {
            'onResponseReceivedEndpoints': [
              {
                'appendContinuationItemsAction': {
                  'continuationItems': [
                    {
                      'compactVideoRenderer': {
                        'videoId': 'other000002',
                        'title': {'simpleText': 'From the second page'},
                      },
                    },
                  ],
                },
              },
            ],
          }
        : talk([]);
    addTearDown(() => answer = null);
    await start(t, size: const Size(390, 2400));
    app.ctl.lookAt(Beside.next);
    await rest(t);
    expect(find.text('From the second page'), findsOneWidget);
    expect(app.ctl.moreToCome, isFalse);
    await stop(t);
  });

  testWidgets('the words follow the video, a finger ends that, and there is a way back', (t) async {
    await start(t);
    app.ctl.lines = [
      for (var i = 0; i < 300; i++)
        Line(
          i * 2,
          i * 2 + 2,
          'This is what is said in line $i${i.isEven ? ', and it is so long that it needs more' : ''}',
        ),
    ];
    app.ctl.setFull(true);
    e.at.value = 100;
    await rest(t);
    app.ctl.lookAt(Beside.words);
    await rest(t);
    Finder line(int i) => find.textContaining('in line $i${i.isEven ? ',' : ''}', skipOffstage: true).hitTestable();
    expect(line(50), findsOneWidget);
    for (var s = 100.0; s < 160; s += 2) {
      e.at.value = s;
      await t.pump(const Duration(milliseconds: 400));
    }
    await rest(t);
    expect(line(79), findsOneWidget);
    await t.flingFrom(t.getCenter(find.byType(BesidePanel)), const Offset(0, 120), 3000);
    await rest(t, 30);
    expect(line(79), findsNothing);
    e.at.value = 162;
    await rest(t);
    expect(line(81), findsNothing, reason: 'nothing moves under somebody who reads elsewhere');
    await t.tap(find.text('To what is said now'));
    await rest(t);
    expect(line(81), findsOneWidget);
    expect(find.text('To what is said now'), findsNothing);
    await stop(t);
  });

  testWidgets('the small picture stands over the finger on the timeline, and holds on to a chapter', (t) async {
    await start(t);
    app.ctl.setFull(true);
    await rest(t);
    await wake(t);
    final line = t.getRect(find.byType(Timeline));
    final f = await t.startGesture(Offset(line.left + line.width * 0.5, line.center.dy));
    await f.moveBy(const Offset(20, 0));
    // Three pixels beside the chapter at 8:00.
    await f.moveTo(Offset(line.left + line.width * 0.8 + 3, line.center.dy));
    await t.pump();
    final tag = find.textContaining('8:00   +');
    expect(tag, findsOneWidget);
    expect(t.getCenter(tag).dx, closeTo(line.left + line.width * 0.8, 40));
    expect(t.getRect(tag).bottom, lessThan(line.top + 24));
    await f.up();
    await t.pump();
    expect(e.at.value, 480);
    await stop(t);
  });

  testWidgets('a tap on the time shows what is left', (t) async {
    await start(t);
    app.ctl.setFull(true);
    e.at.value = 100;
    await rest(t);
    await wake(t);
    await t.tap(find.descendant(of: find.byType(Stage), matching: find.text('1:40 of 10:00')));
    await t.pump();
    expect(find.text('8:20 left of 10:00'), findsOneWidget);
    await stop(t);
  });

  testWidgets('while the video fills the screen, nothing below it is drawn or moves', (t) async {
    await start(t);
    app.ctl.setFull(true);
    await rest(t, 60);
    expect(t.binding.transientCallbackCount, 0);
    expect(find.byIcon(PhFill.house), findsNothing);
    expect(find.byIcon(PhFill.house, skipOffstage: false), findsWidgets);
    var built = 0;
    debugOnRebuildDirtyWidget = (_, _) => built++;
    for (var i = 0; i < 10; i++) {
      e.at.value += 0.04;
      await t.pump(const Duration(milliseconds: 40));
    }
    debugOnRebuildDirtyWidget = null;
    expect(built, lessThan(60));
    app.ctl.setFull(false);
    app.ctl.show(false);
    await rest(t);
    expect(find.byIcon(PhFill.house), findsWidgets);
    await stop(t);
  });

  testWidgets('it fits on small screens and with large letters', (t) async {
    // The letters of a test are far wider than real ones.
    await t.runAsync(loadFonts);
    for (final (size, letters) in [
      (const Size(568, 320), 1.0),
      (const Size(568, 320), 1.6),
      (const Size(320, 568), 1.6),
      (const Size(1180, 820), 1.0),
    ]) {
      t.platformDispatcher.textScaleFactorTestValue = letters;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await start(t, size: size);
      app.ctl.lines = [for (var i = 0; i < 40; i++) Line(i * 2, i * 2 + 2, 'What is said in line $i')];
      app.lib.queue.add(const Video(id: 'other000009', title: 'What comes after this one', seconds: 500));
      app.ctl.setFull(true);
      await rest(t);
      expect(t.takeException(), isNull, reason: '$size $letters whole');
      for (final b in Beside.values) {
        app.ctl.lookAt(b);
        await rest(t, 6);
        await wake(t);
        expect(t.takeException(), isNull, reason: '$size $letters $b');
      }
      e.playing.value = true;
      e.at.value = 595;
      await rest(t, 3);
      expect(find.textContaining('Next in'), findsOneWidget);
      expect(t.takeException(), isNull, reason: '$size $letters coming');
      await stop(t);
    }
  });
}
