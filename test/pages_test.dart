import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:yfvp/core/say.dart';
import 'package:yfvp/data/feed.dart';
import 'package:yfvp/data/library.dart';
import 'package:yfvp/main.dart';
import 'package:yfvp/pages/channel.dart';
import 'package:yfvp/ui/app.dart';
import 'package:yfvp/ui/bits.dart';
import 'package:yfvp/ui/brand.dart';
import 'package:yfvp/ui/glow.dart';
import 'package:yfvp/ui/pieces.dart';
import 'package:yfvp/youtube/models.dart';

import 'support/fake.dart';

String uc(int n) => 'UC${'$n'.padLeft(22, 'a')}';
Video video(int n, {bool short = false, String? by, int seconds = 700, int hours = 1}) => Video(
  id: 'video$n'.padRight(11, 'x'),
  title: 'Video number $n',
  channel: 'Channel ${by ?? 'one'}',
  channelId: by,
  avatar: by == null ? null : 'https://yt3.ggpht.com/$by=s88',
  seconds: seconds,
  short: short,
  at: DateTime.now().subtract(Duration(hours: hours)),
);

void main() {
  late App app;
  late List<String> asked;

  Future<void> start(WidgetTester t, {Size size = const Size(390, 844), void Function(App a)? before}) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    asked = [];
    app = fakeApp(
      fakeWeb((r) {
        asked.add(r.url.path);
        return r.url.path.endsWith('/player') ? player(r.url.queryParameters['id']!) : null;
      }),
    );
    app.lib.set((s) => s.welcomed = true);
    // The pictures are only late here, not gone. For one that is gone it would ask.
    app.pictures.outside = (_) async => http.Response('', 503);
    before?.call(app);
    await t.pumpWidget(Yfvp(app));
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> rest(WidgetTester t, [int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> stop(WidgetTester t) async {
    expect(t.takeException(), isNull);
    app.ctl.dispose();
    app.faces.dispose();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 60));
  }

  test('one is not many', () {
    expect(
      [many(1, 'video'), many(0, 'video'), many(2, 'channel'), views(1), views(16400)],
      ['1 video', '0 videos', '2 channels', '1 view', '16.4K views'],
    );
  });

  testWidgets(
    'the picture of a channel opens it before the picture is there, and when the list did not say who it is',
    (t) async {
      await start(
        t,
        before: (a) {
          a.lib.follows.add(Channel(id: uc(1), name: 'Channel one', avatar: 'https://yt3.ggpht.com/one=s88'));
          a.feeds.show([video(1), video(2)]);
        },
      );
      await t.tap(find.descendant(of: find.byType(VideoCard).first, matching: find.byType(Avatar)));
      await rest(t);
      expect(find.byType(ChannelPage), findsOneWidget);
      expect(app.ctl.video, isNull);
      await stop(t);
    },
  );

  testWidgets('home has rows out of what is known, no video twice, no Shorts, and asks nothing for it', (t) async {
    final begun = [for (var i = 20; i < 24; i++) video(i, by: uc(2))];
    await start(
      t,
      size: const Size(390, 6000),
      before: (a) {
        for (final v in begun) {
          a.lib.seen[v.id] = Seen(v, DateTime.now(), 300);
        }
        a.lib.later.addAll([video(30), video(31)]);
        a.lib.follows.add(Channel(id: uc(1), name: 'Channel one', avatar: 'https://yt3.ggpht.com/one=s88'));
        a.feeds.show([
          for (var i = 0; i < 12; i++) video(i, by: uc(1)),
          ...begun,
          video(50, by: uc(2), hours: 72),
          video(51, by: uc(2), hours: 80),
          video(52, by: uc(3), short: true),
        ]);
      },
    );
    await rest(t);
    expect(find.text('Not finished yet'), findsOneWidget);
    expect(find.text('For later'), findsOneWidget);
    expect(find.textContaining('Go on, '), findsOneWidget);
    expect(find.byType(RailVideo), findsNWidgets(5));
    final cards = t.widgetList<VideoCard>(find.byType(VideoCard)).map((c) => c.v.id).toList();
    expect(cards, hasLength(14));
    expect(cards.toSet().intersection(begun.map((v) => v.id).toSet()), isEmpty);
    expect(cards, isNot(contains(video(52).id)));
    expect(asked.where((p) => p.endsWith('/browse') || p.endsWith('/next')), isEmpty);
    await stop(t);
  });

  testWidgets('a button over the feed leaves only that part of it', (t) async {
    await start(
      t,
      size: const Size(390, 4000),
      before: (a) {
        a.lib.follows.add(Channel(id: uc(1), name: 'Channel one', avatar: 'https://yt3.ggpht.com/one=s88'));
        a.feeds.show([for (var i = 0; i < 8; i++) video(i, by: uc(1), seconds: i < 3 ? 200 : 900)]);
      },
    );
    expect(find.byType(VideoCard), findsNWidgets(8));
    await t.tap(find.text('Under 10 min'));
    await rest(t);
    expect(find.byType(VideoCard), findsNWidgets(3));
    await t.tap(find.text('All'));
    await rest(t);
    expect(find.byType(VideoCard), findsNWidgets(8));
    await stop(t);
  });

  testWidgets('new videos wait for a tap and do not push the others away', (t) async {
    await start(
      t,
      before: (a) {
        a.lib.follows.add(Channel(id: uc(1), name: 'Channel one', avatar: 'https://yt3.ggpht.com/one=s88'));
        a.feeds.show([for (var i = 0; i < 8; i++) video(i, by: uc(1))]);
      },
    );
    final f = app.feeds.lists[FeedKind.following]!;
    var taken = false;
    f.waiting = () {
      taken = true;
      f.waiting = null;
    };
    app.feeds.show(f.videos);
    await rest(t);
    await t.tap(find.text('New videos'));
    await rest(t);
    expect(taken, isTrue);
    await stop(t);
  });

  testWidgets('a Short says how often it was seen', (t) async {
    await start(t);
    await t.pumpWidget(
      AppScope(
        app: app,
        child: MaterialApp(
          theme: lookOf(yfvp.dark),
          home: Center(
            child: SizedBox(width: 180, height: 290, child: ShortTile(video(1, short: true).copyWith(views: 16400))),
          ),
        ),
      ),
    );
    await t.pump();
    expect(find.text('Video number 1'), findsOneWidget);
    expect(find.textContaining('16.4K views'), findsOneWidget);
    await stop(t);
  });

  group('the glow on the whole screen', () {
    final whole = find.byWidgetPredicate((w) => w is Glow && w.whole);

    Future<void> full(WidgetTester t, Size size) async {
      await start(t, size: size);
      await app.ctl.open(video(1));
      await rest(t);
      expect(app.ctl.failure, isNull);
      expect(whole, findsNothing);
      app.ctl.setFull(true);
      await rest(t);
    }

    testWidgets('stands beside the video, and goes when it is switched off', (t) async {
      await full(t, const Size(844, 390));
      expect(whole, findsOneWidget);
      app.lib.set((s) => s.glow = false);
      app.ctl.say('x');
      await rest(t);
      expect(whole, findsNothing);
      await stop(t);
    });

    testWidgets('may go again before it has begun', (t) async {
      await start(t, size: const Size(844, 390));
      await app.ctl.open(video(1));
      await rest(t);
      app.ctl.setFull(true);
      await rest(t, 3);
      expect(whole, findsOneWidget);
      app.ctl.setFull(false);
      await rest(t);
      expect(whole, findsNothing);
      await stop(t);
    });

    testWidgets('is not there when the video fills the screen', (t) async {
      await full(t, const Size(960, 540));
      expect(whole, findsNothing);
      await stop(t);
    });
  });
}
