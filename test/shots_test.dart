// Draws every page with whole answers that YouTube really gave (see recorded_test.dart) into the folder YFVP_SHOTS, to look at.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfvp/core/json.dart' hide find;
import 'package:yfvp/data/library.dart';
import 'package:yfvp/main.dart';
import 'package:yfvp/pages/bring.dart';
import 'package:yfvp/pages/channels.dart';
import 'package:yfvp/pages/history.dart';
import 'package:yfvp/pages/library.dart';
import 'package:yfvp/pages/playlist.dart';
import 'package:yfvp/ui/download.dart';
import 'package:yfvp/pages/features.dart';
import 'package:yfvp/pages/filters.dart';
import 'package:yfvp/pages/playing.dart';
import 'package:yfvp/pages/sign_in.dart';
import 'package:yfvp/pages/trust.dart';
import 'package:yfvp/pages/you.dart';
import 'package:yfvp/ui/bits.dart';
import 'package:yfvp/ui/menu.dart';
import 'package:yfvp/ui/sheets.dart';
import 'package:yfvp/ui/stage.dart';
import 'package:yfvp/youtube/parse.dart';

import 'support/fake.dart';

void main() {
  final a = Platform.environment['YFVP_RECORDED'],
      out = Platform.environment['YFVP_SHOTS'],
      tv = Platform.environment['YFVP_TV'];
  final only = Platform.environment['ONLY']?.split(',');
  J web(String p) {
    final f = File('$a/extractor/src/test/resources/mocks/v1/org/schabi/newpipe/extractor/services/youtube/$p.json');
    return jsonDecode(asMap(asMap(jsonDecode(f.readAsStringSync()))!['response'])!['responseBody']! as String) as J;
  }

  for (final (name, size, dark) in [
    ('phone', const Size(390, 844), false),
    ('night', const Size(390, 844), true),
    ('desk', const Size(1360, 860), false),
  ]) {
    testWidgets(name, skip: out == null || a == null, (t) async {
      HttpOverrides.global = null;
      final ctx = SecurityContext(withTrustedRoots: true);
      final ca = Platform.environment['SSL_CERT_FILE'];
      if (ca != null) ctx.setTrustedCertificates(ca);
      await t.runAsync(loadFonts);
      t.view
        ..physicalSize = size * 2
        ..devicePixelRatio = 2
        ..padding = name == 'desk' ? FakeViewPadding.zero : const FakeViewPadding(top: 118, bottom: 68)
        ..viewPadding = name == 'desk' ? FakeViewPadding.zero : const FakeViewPadding(top: 118, bottom: 68);
      addTearDown(t.view.reset);
      final real = IOClient(HttpClient(context: ctx));
      const mai = 'stream/youtubestreamextractordefault/streamsegmentsmailab/generated_mock_';
      final web_ = fakeWeb((r) {
        final b = r.method == 'POST' ? asMap(jsonDecode(r.body)) : null;
        return switch (r.url.path) {
          '/youtubei/v1/search' => web(
            'search/youtubesearchextractor/${b?['params'] == 'EgIQAg%3D%3D' ? 'channel' : 'videos'}/generated_mock_1',
          ),
          '/youtubei/v1/next' when b?['continuation'] != null => web(
            'youtubecommentsextractor/pinned/generated_mock_2',
          ),
          '/youtubei/v1/next' => web('${mai}5'),
          '/youtubei/v1/player' => web('${mai}1'),
          '/youtubei/v1/browse'
              when Platform.environment['YFVP_SHORTS'] != null && '${b?['params']}'.startsWith('EgZzaG9y') =>
            jsonDecode(File(Platform.environment['YFVP_SHORTS']!).readAsStringSync()),
          '/youtubei/v1/browse' => web('youtubechannelextractor/kurzgesagt/generated_mock_1'),
          '/votes' => {'likes': 73113, 'dislikes': 2210},
          _ => null,
        };
      });
      final app = fakeApp(
        web_,
        engine: FakeEngine(
          picture: () => const Image(image: _Still(), fit: BoxFit.cover),
        ),
      );
      app.pictures.outside = (u) async {
        final kept = File('$out/pictures/${sha1.convert(utf8.encode(u))}');
        if (kept.existsSync()) return http.Response.bytes(kept.readAsBytesSync(), 200);
        final r = await real.get(Uri.parse(u));
        if (r.statusCode == 200) {
          kept
            ..createSync(recursive: true)
            ..writeAsBytesSync(r.bodyBytes);
        }
        return r;
      };
      final lib = app.lib;
      final found = readPage(web('search/youtubesearchextractor/videos/generated_mock_1')).videos;
      final more = readAbout(web('${mai}5'), 'ud9d5cMDP_0');
      lib.set((s) {
        s
          ..welcomed = true
          ..look = dark ? 'dark' : 'light'
          ..noShorts = true
          ..noAi = true;
      });
      final now = DateTime.now();
      for (final (i, v) in more.related.take(9).indexed) {
        lib.seen[v.id] = Seen(
          v,
          now.subtract(Duration(hours: i * 5)),
          (v.seconds ?? 600) * (i.isOdd ? 1 : 0.15 + i * 0.09),
        );
      }
      for (final (i, m) in [24, 61, 12, 0, 45, 88, 37].indexed) {
        lib.days[Library.day(now.subtract(Duration(days: i)))] = m * 60;
      }
      if (tv != null) {
        lib.follows.addAll(
          readFollowed(
            jsonDecode(
              File('$tv/youtubeapi/src/test/resources/browse/tv/2026.02.21_subscriptions.json').readAsStringSync(),
            ) as J,
          ).take(40),
        );
      }
      lib.later.addAll(more.related.skip(3).take(4));
      lib.lists.add(Playlist('p1', 'Cooking on Sundays', found.take(5).toList()));
      lib.groups.addAll([Group('Science', {}), Group('Cooking', {})]);
      lib.words.addAll(['prank', 'reaction']);
      app.feeds.show(found.followedBy(more.related).toList());
      lib.searches.addAll(['vitamin d', 'how to fix a bike', 'lofi']);
      for (final (i, v) in found.skip(2).take(4).indexed) {
        lib.saved[v.id] = SavedVideo(
          video: v,
          at: now,
          height: i == 1 ? 0 : 1080,
          bytes: 84361446 ~/ (i + 1),
          done: i < 3,
        );
      }
      app.saver.part[found[5].id] = 0.43;

      final key = GlobalKey();
      await t.pumpWidget(RepaintBoundary(key: key, child: Yfvp(app)));
      Future<void> settle([int n = 6]) async {
        for (var i = 0; i < n; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 90)));
          await t.pump(const Duration(milliseconds: 260));
        }
      }

      Future<void> shoot(String s) async {
        if (only != null && !only.contains(s)) return;
        await settle();
        await t.runAsync(() async {
          final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(
            pixelRatio: name == 'desk' ? 1 : 1.3,
          );
          final b = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$out/$name-$s.png').writeAsBytesSync(b!.buffer.asUint8List());
        });
        final e = t.takeException();
        if (e != null) stdout.writeln('!! $name $s: $e');
      }

      Future<void> page(String s, Widget w) async {
        if (only != null && !only.contains(s)) return;
        openPageOf(app, w);
        await settle(2);
        await shoot(s);
        app.nav.currentState!.pop();
        await settle(2);
      }

      await settle();
      await shoot('home');
      app.search.value = 'vitamin d';
      app.tab.value = 1;
      await settle();
      await shoot('search');
      app.search.value = '';
      t.state<EditableTextState>(find.byType(EditableText).first);
      await t.enterText(find.byType(EditableText).first, '');
      await shoot('searchpage');
      app.tab.value = 3;
      await shoot('library');
      await page('history', const HistoryPage());
      await page('channels', const ChannelsPage());
      await page('allchannels', const AllChannelsPage());
      await page('later', const LaterPage());
      await page('downloads', const DownloadsPage());
      await page('files', const FilesPage());
      await page('list', PlaylistPage.mine(lib.lists.first));
      app.tab.value = 4;
      await shoot('you');
      await page('signin', const SignInPage());
      await page('bring', const BringPage());
      await page('trust', const TrustPage());
      await page('playing', const PlayingPage());
      await page('time', const TimePage());
      await page('filters', const FiltersPage());
      await page('features', const FeaturesPage());
      app.tab.value = 0;
      openChannel(t.element(find.byType(VideoCard, skipOffstage: false).first), 'UCsXVk37bltHxD1rDPwtNM8Q');
      await settle();
      await shoot('channel');
      await t.tap(find.text('Shorts').hitTestable());
      await settle();
      await shoot('shorts');
      app.nav.currentState!.popUntil((r) => r.isFirst);
      await t.runAsync(() => app.ctl.open(more.video));
      await settle(10);
      (app.ctl.engine! as FakeEngine).at.value = 175;
      await shoot('watch');
      showDownload(t.element(find.byType(Stage)), app.ctl.video!);
      await shoot('download');
      Navigator.of(app.nav.currentContext!, rootNavigator: true).pop();
      await settle(3);
      app.ctl.hold(2);
      await shoot('hold');
      app.ctl.keepHold();
      app.ctl.release();
      await shoot('locked');
      app.ctl.release(unlock: true);
      showPlayerSheet(t.element(find.byType(Stage)));
      await shoot('settings');
      Navigator.of(app.nav.currentContext!, rootNavigator: true).pop();
      await settle(3);
      app.ctl.show(false);
      await settle();
      await shoot('mini');
      app.tab.value = 2;
      await shoot('tabs');
      app.ctl.show(true);
      await settle(4);
      app.ctl.setFull(true);
      if (name != 'desk') t.view.physicalSize = Size(size.height, size.width) * 2;
      await shoot('full');
      app.ctl.close();
      await settle(4);
      app.lib.set((s) => s.welcomed = false);
      if (name != 'desk') t.view.physicalSize = size * 2;
      await shoot('start');
      app.ctl.dispose();
      real.close();
      await t.pumpWidget(const SizedBox());
      await settle(2);
    });
  }
}

class _Still extends ImageProvider<_Still> {
  const _Still();
  @override
  Future<_Still> obtainKey(ImageConfiguration c) async => this;
  @override
  ImageStreamCompleter loadImage(_Still k, ImageDecoderCallback decode) => OneFrameImageStreamCompleter(() async {
    final c = await decode(
      await ui.ImmutableBuffer.fromUint8List(File(Platform.environment['YFVP_STILL']!).readAsBytesSync()),
    );
    return ImageInfo(image: (await c.getNextFrame()).image);
  }());
}
