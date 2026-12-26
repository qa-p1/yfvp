import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfvp/core/failure.dart';
import 'package:yfvp/core/web.dart';
import 'package:yfvp/data/library.dart';
import 'package:yfvp/data/saver.dart';
import 'package:yfvp/main.dart';
import 'package:yfvp/pages/channel.dart';
import 'package:yfvp/pages/library.dart';
import 'package:yfvp/pages/playlist.dart';
import 'package:yfvp/ui/app.dart';
import 'package:yfvp/ui/bits.dart';
import 'package:yfvp/ui/menu.dart';
import 'package:yfvp/youtube/models.dart';

import 'support/fake.dart';

const uc = 'UCaaaaaaaaaaaaaaaaaaaaaa';
String vid(int n) => 'v$n'.padRight(11, 'x');
Video video(int n) => Video(id: vid(n), title: 'Number $n', channel: 'One', channelId: uc, seconds: 600);
Map<String, Object?> item(int n) => {
  'videoRenderer': {
    'videoId': vid(n),
    'title': {'simpleText': 'Number $n'},
    'lengthText': {'simpleText': '10:00'},
  },
};
Map<String, Object?> more(String t) => {
  'continuationItemRenderer': {
    'continuationCommand': {'token': t},
  },
};

void main() {
  late App app;
  late List<String> asked;

  /// Answers come when the test says so, or at once.
  late Map<String, Completer<void>> late_;

  Future<void> rest(WidgetTester t, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> start(WidgetTester t, Object? Function(String path, Map<String, Object?> body) answer) async {
    t.view
      ..physicalSize = const Size(390, 1600)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    asked = [];
    late_ = {};
    app = fakeApp(
      Web(
        client: MockClient((r) async {
          if (r.url.path == '/complete/search') {
            await late_['ideas']?.future;
            return http.Response('["x",[["cats and dogs"],["cats at night"]]]', 200);
          }
          if (r.method != 'POST') return http.Response('', 404);
          final b = (jsonDecode(r.body) as Map).cast<String, Object?>();
          final key = '${b['continuation'] ?? b['query'] ?? b['browseId'] ?? b['videoId'] ?? ''}';
          asked.add(key);
          await late_[key]?.future;
          final a = r.url.path.endsWith('/player') ? player('${b['videoId']}') : answer(r.url.path, b);
          return a == null ? http.Response('', 404) : http.Response(jsonEncode(a), 200);
        }),
      ),
    );
    app.pictures.outside = (_) async => http.Response('', 503);
    app.lib.set((s) => s.welcomed = true);
    await t.pumpWidget(Yfvp(app));
    await rest(t);
  }

  Future<void> stop(WidgetTester t) async {
    expect(t.takeException(), isNull);
    app.ctl.dispose();
    app.faces.dispose();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 60));
  }

  testWidgets('ideas that come late do not cover what was found', (t) async {
    await start(
      t,
      (_, b) => {
        'contents': [item(1)],
      },
    );
    app.tab.value = 1;
    await rest(t);
    final ideas = late_['ideas'] = Completer<void>();
    await t.enterText(find.byType(EditableText).hitTestable(), 'cats');
    await t.pump(const Duration(milliseconds: 300));
    await t.testTextInput.receiveAction(TextInputAction.done);
    await rest(t);
    expect(find.text('Number 1'), findsWidgets);
    ideas.complete();
    await rest(t);
    expect(find.textContaining('at night', findRichText: true), findsNothing);
    expect(find.text('Number 1'), findsWidgets);
    await stop(t);
  });

  testWidgets('another order on a channel does not wait for the first one, and does not mix with it', (t) async {
    Map<String, Object?> chip(String name, String token) => {
      'chipViewModel': {
        'text': name,
        'tapCommand': {
          'continuationCommand': {'token': token},
        },
      },
    };
    await start(t, (_, b) {
      if (b['continuation'] == 'page2') {
        return {
          'c': [item(8), item(9)],
        };
      }
      if (b['continuation'] == 'popular') {
        return {
          'c': [item(5)],
        };
      }
      return {
        'metadata': {
          'channelMetadataRenderer': {'externalId': uc, 'title': 'One'},
        },
        'contents': [chip('Latest', 'latest'), chip('Popular', 'popular'), item(1), item(2), more('page2')],
      };
    });
    final page = late_['page2'] = Completer<void>();
    unawaited(app.nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const ChannelPage(id: uc))));
    await rest(t);
    expect(asked, contains('page2'), reason: 'the list is short, so the rest is on its way');
    await t.tap(find.text('Newest'));
    await rest(t);
    await t.tap(find.text('Most watched'));
    await rest(t);
    page.complete();
    await rest(t);
    final now = t.widgetList<VideoRow>(find.byType(VideoRow)).map((r) => r.v.title);
    expect(now, ['Number 5']);
    await stop(t);
  });

  testWidgets('a whole playlist is kept, once, and can get another name', (t) async {
    await start(
      t,
      (_, b) => switch (b['continuation']) {
        'two' => {
          'c': [item(3), item(4), more('three')],
        },
        'three' => {
          'c': [item(5)],
        },
        _ => {
          'metadata': {'title': 'A long one'},
          'contents': [for (var i = 1; i < 3; i++) item(i), more('two')],
        },
      },
    );
    unawaited(
      app.nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const PlaylistPage.youtube('PLx', 'A long one')),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    for (var i = 0; i < 2; i++) {
      await t.tap(find.bySemanticsLabel('Keep it in my library'));
      await rest(t, 10);
    }
    expect(app.lib.lists.single.videos.map((v) => v.title), [for (var i = 1; i < 6; i++) 'Number $i']);
    app.nav.currentState!.pop();
    unawaited(
      app.nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => PlaylistPage.mine(app.lib.lists.single))),
    );
    await rest(t);
    await t.tap(find.byIcon(Ph.pencilSimple));
    await rest(t);
    await t.enterText(find.descendant(of: find.byType(NewList), matching: find.byType(EditableText)), 'Shorter');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await rest(t);
    expect(app.lib.lists.single.name, 'Shorter');
    expect(find.text('Shorter'), findsOneWidget);
    await stop(t);
  });

  testWidgets('finished videos leave watch later with one tap, and come back in their order', (t) async {
    await start(t, (_, _) => null);
    app.lib.later.addAll([for (var i = 0; i < 4; i++) video(i)]);
    for (final i in [1, 3]) {
      app.lib.seen[vid(i)] = Seen(video(i), DateTime.now(), 595);
    }
    unawaited(app.nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const LaterPage())));
    await rest(t);
    await t.tap(find.text('Take out what is finished'));
    await rest(t);
    expect(app.lib.later.map((v) => v.title), ['Number 0', 'Number 2']);
    app.ctl.note.value!.run!();
    await rest(t);
    expect(app.lib.later.map((v) => v.title), [for (var i = 0; i < 4; i++) 'Number $i']);
    await stop(t);
  });

  testWidgets('a deleted download can be taken back for a moment', (t) async {
    await start(t, (_, _) => null);
    app.lib.saved[vid(1)] = SavedVideo(video: video(1), at: DateTime.now(), done: true);
    app.saver.leave(vid(1));
    expect(app.saver.leaving, {vid(1)});
    app.saver.stay(vid(1));
    await t.pump(const Duration(seconds: 7));
    expect(app.lib.saved, isNotEmpty);
    app.saver.leave(vid(1));
    await t.pump(const Duration(seconds: 7));
    expect(app.lib.saved, isEmpty);
    await stop(t);
  });

  test('a download waits for Wi-Fi when it was told to', () async {
    var free = false;
    final players = <String>[];
    final a = fakeApp(
      fakeWeb((r) {
        if (!r.url.path.endsWith('/player')) return {'a': 1};
        players.add(r.url.queryParameters['id']!);
        return player(r.url.queryParameters['id']!);
      }),
    );
    final s = Saver(a.web, a.resolver, a.lib, a.saver.dir, wifi: () async => free);
    a.lib.set((s) => s.downloadWifi = true);
    s.save(video(1), 720);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(s.trouble[vid(1)]?.kind, Trouble.offline);
    expect(players, isEmpty);
    free = true;
    s.goOn();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(players, contains(vid(1)));
    await s.remove(vid(1));
    s.dispose();
    a.ctl.dispose();
  });
}
