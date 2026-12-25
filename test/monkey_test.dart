// Somebody taps, swipes, types and goes back without any sense, on every page, with whole answers that YouTube really gave (see
// recorded_test.dart). Nothing may break. MONKEY=<first number>-<last number> tries other ways through it.
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:yfvp/core/json.dart' hide find;
import 'package:yfvp/data/library.dart';
import 'package:yfvp/main.dart';
import 'package:yfvp/youtube/parse.dart';

import 'support/fake.dart';

void main() {
  final a = Platform.environment['YFVP_RECORDED'];
  final ways = (Platform.environment['MONKEY'] ?? '1-12').split('-').map(int.parse).toList();
  final kept = <String, J>{};
  J web(String p) => kept[p] ??= () {
    final f = File('$a/extractor/src/test/resources/mocks/v1/org/schabi/newpipe/extractor/services/youtube/$p.json');
    return jsonDecode(asMap(asMap(jsonDecode(f.readAsStringSync()))!['response'])!['responseBody']! as String) as J;
  }();

  for (var way = ways.first; way <= ways.last; way++) {
    testWidgets('way ${'$way'.padLeft(3, '0')}', skip: a == null, (t) async {
      final dice = Random(way), wide = way % 3 == 0;
      await t.runAsync(loadFonts);
      t.view
        ..physicalSize = (wide ? const Size(1200, 800) : const Size(390, 844)) * 2
        ..devicePixelRatio = 2
        ..padding = wide ? FakeViewPadding.zero : const FakeViewPadding(top: 118, bottom: 68)
        ..viewPadding = wide ? FakeViewPadding.zero : const FakeViewPadding(top: 118, bottom: 68);
      addTearDown(t.view.reset);
      const mai = 'stream/youtubestreamextractordefault/streamsegmentsmailab/generated_mock_';
      final engine = FakeEngine();
      final app = fakeApp(
        fakeWeb((r) async {
          await Future<void>.delayed(Duration(milliseconds: dice.nextInt(900)));
          if (dice.nextInt(12) == 0) throw const SocketException('gone');
          if (dice.nextInt(25) == 0) return http.Response('', 500);
          final b = r.method == 'POST' ? asMap(jsonDecode(r.body)) : null;
          return switch (r.url.path) {
            '/youtubei/v1/search' => web(
              'search/youtubesearchextractor/${b?['params'] == 'EgIQAg%3D%3D' ? 'channel' : 'videos'}/generated_mock_1',
            ),
            '/youtubei/v1/next' when b?['continuation'] != null => web(
              'youtubecommentsextractor/pinned/generated_mock_2',
            ),
            '/youtubei/v1/next' => web('${mai}5'),
            '/youtubei/v1/player' => player('${b?['videoId']}'),
            '/youtubei/v1/browse' => web('youtubechannelextractor/kurzgesagt/generated_mock_1'),
            '/votes' => {'likes': 73113, 'dislikes': 2210},
            _ => null,
          };
        }),
        engine: engine,
      );
      app.pictures.outside = (_) async => http.Response('', 404);
      app.lib.set((s) => s.welcomed = way.isEven);
      final found = readPage(web('search/youtubesearchextractor/videos/generated_mock_1')).videos;
      final more = readAbout(web('${mai}5'), 'ud9d5cMDP_0').related;
      final now = DateTime.now(), lib = app.lib;
      for (final (i, v) in more.take(9).indexed) {
        lib.seen[v.id] = Seen(
          v,
          now.subtract(Duration(hours: i * 5)),
          (v.seconds ?? 600) * (i.isOdd ? 1 : .15 + i * .09),
        );
      }
      lib.later.addAll(more.skip(3).take(4));
      lib.lists.add(Playlist('p1', 'Cooking on Sundays', found.take(5).toList()));
      lib.groups.addAll([Group('Science', {}), Group('Cooking', {})]);
      lib.words.addAll(['prank', 'reaction']);
      lib.searches.addAll(['vitamin d', 'how to fix a bike', 'lofi']);
      app.feeds.show(found.followedBy(more).toList());
      await t.pumpWidget(Yfvp(app));
      await t.pump(const Duration(seconds: 1));

      final did = <String>[];
      final size = t.view.physicalSize / 2;
      Offset where() => Offset(dice.nextDouble() * size.width, dice.nextDouble() * size.height);
      final broken = <String, String>{};
      final tell = FlutterError.onError;
      FlutterError.onError = (d) {
        final all = '$d\n${d.stack}';
        final at = RegExp(r'(?:yfvp/(?:lib|packages)/|package:yf(?:vp|_kit)/)[^ )]+')
            .allMatches(all)
            .map((m) => m[0]!)
            .where((x) => !x.contains('ui/app.dart'))
            .take(3)
            .join(' ');
        broken['${d.exceptionAsString().split('\n').first} at $at'] ??= did.skip(max(0, did.length - 8)).join(', ');
      };
      void fine() {
        final x = t.takeException();
        if (x != null) broken['$x'] ??= did.skip(max(0, did.length - 8)).join(', ');
      }

      for (var step = 0; step < 700; step++) {
        final p = where();
        final to = '${p.dx.round()},${p.dy.round()}';
        switch (dice.nextInt(14)) {
          case 0 || 1 || 2 || 3 || 4 || 5:
            did.add('tap $to');
            await t.tapAt(p);
          case 6:
            final by = Offset((dice.nextDouble() - .5) * 500, (dice.nextDouble() - .5) * 200);
            did.add('fling $to by ${by.dx.round()},${by.dy.round()}');
            await t.flingFrom(p, by, 300 + dice.nextDouble() * 2500);
          case 7 || 8:
            final by = Offset(0, (dice.nextDouble() - .5) * 1200);
            did.add('scroll $to by ${by.dy.round()}');
            await t.flingFrom(p, by, 300 + dice.nextDouble() * 4000);
          case 9:
            did.add('hold $to');
            final f = await t.startGesture(p);
            await t.pump(Duration(milliseconds: 200 + dice.nextInt(700)));
            await f.moveBy(Offset((dice.nextDouble() - .5) * 200, (dice.nextDouble() - .5) * 200));
            await t.pump(const Duration(milliseconds: 50));
            await f.up();
          case 10:
            did.add('back');
            await t.binding.handlePopRoute();
          case 11:
            did.add('type');
            if (t.testTextInput.isVisible) {
              t.testTextInput.enterText(
                ['cats', '', 'a b', 'https://youtu.be/abcdefghijk', '@x', '😀'][dice.nextInt(6)],
              );
              await t.pump(const Duration(milliseconds: 40));
              if (dice.nextBool()) await t.testTextInput.receiveAction(TextInputAction.search);
            }
          case 12:
            did.add('two taps $to');
            await t.tapAt(p);
            await t.pump(const Duration(milliseconds: 80));
            await t.tapAt(p);
          case 13:
            if (dice.nextInt(4) == 0) {
              did.add('turn');
              t.view.physicalSize = t.view.physicalSize.flipped;
              await t.pump(const Duration(milliseconds: 300));
              fine();
              t.view.physicalSize = t.view.physicalSize.flipped;
            } else if (engine.source != null) {
              did.add('end');
              engine.at.value = max(0, engine.length.value - 1);
              engine.onEnd?.call();
            }
        }
        await t.pump(Duration(milliseconds: dice.nextInt(5) == 0 ? 1200 : dice.nextInt(300)));
        fine();
      }
      // It still does what it is there for.
      app.ctl.dispose();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
      fine();
      FlutterError.onError = tell;
      for (final e in broken.entries) {
        debugPrint('!! ${e.key.replaceAll('\n', ' ')}  <-  ${e.value}');
      }
      expect(broken.entries.map((e) => '${e.key}  <-  ${e.value}').join('\n'), isEmpty);
    });
  }
}
