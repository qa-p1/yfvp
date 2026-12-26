import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:yfvp/core/failure.dart';
import 'package:yfvp/data/library.dart';
import 'package:yfvp/player/ctl.dart';
import 'package:yfvp/player/engine.dart';
import 'package:yfvp/ui/app.dart';
import 'package:yfvp/youtube/models.dart';

import 'support/fake.dart';

const one = Video(id: 'aaaaaaaaaaa', title: 'One', seconds: 600);
const two = Video(id: 'bbbbbbbbbbb', title: 'Two', seconds: 300);

/// Breaks while it is still opening, as often as it is told to.
class _Breaks extends FakeEngine {
  int left = 1;
  @override
  Future<void> open(Source s) async {
    await super.open(s);
    if (left-- > 0) onError?.call('403');
  }
}

void main() {
  late App app;
  late FakeEngine e;
  late bool net;
  Ctl ctl() => app.ctl;

  void start({FakeEngine? engine, Map<String, Object?> Function(String id)? answer}) {
    e = engine ?? FakeEngine();
    net = true;
    app = fakeApp(
      fakeWeb((r) {
        if (!net) throw const SocketException('gone');
        if (r.url.path.endsWith('/player')) return (answer ?? player)(r.url.queryParameters['id']!);
        return r.url.path.startsWith('/youtubei') ? {'a': 1} : http.Response('', 404);
      }),
      engine: e,
    );
  }

  Future<void> stop(WidgetTester t) async {
    app.ctl.dispose();
    await t.pump(const Duration(seconds: 60));
  }

  testWidgets('without internet it begins where it should, and goes on by itself when that is back', (t) async {
    start();
    await ctl().open(one);
    await t.pump();
    e.at.value = 400;
    net = false;
    ctl().open(two);
    await t.pump(const Duration(seconds: 8));
    expect(ctl().failure?.kind, Trouble.offline);
    expect((ctl().at, ctl().length), (0, 300), reason: 'these numbers belong to the video before');
    net = true;
    await t.pump(const Duration(seconds: 30));
    expect(ctl().failure, isNull);
    expect(e.source!.start, 0);
    expect(ctl().playing, isTrue);
    await stop(t);
  });

  testWidgets('the limit for a day is said once, and going on is going on', (t) async {
    start();
    app.lib.set((s) => s.dayLimit = 15);
    app.lib.days[Library.day(DateTime.now())] = 15 * 60 - 3;
    await ctl().open(one);
    await t.pump(const Duration(seconds: 7));
    expect(ctl().playing, isFalse);
    expect(ctl().note.value?.action, 'Go on');
    ctl().play();
    await t.pump(const Duration(seconds: 20));
    expect(ctl().playing, isTrue);
    await stop(t);
  });

  testWidgets('what breaks while it opens is tried again', (t) async {
    start(engine: _Breaks());
    await ctl().open(one);
    await t.pump(const Duration(seconds: 2));
    expect(e.said.where((x) => x == 'open').length, 2);
    expect((ctl().loading, ctl().failure), (false, null));
    await stop(t);
  });

  testWidgets('a paused video whose address ran out stays paused', (t) async {
    start();
    await ctl().open(one);
    ctl().pause();
    e.onError!('403');
    await t.pump(const Duration(seconds: 2));
    expect(e.said.where((x) => x == 'open').length, 2);
    expect(ctl().playing, isFalse);
    await stop(t);
  });

  testWidgets('a bare link gets its real name, also in the list of open videos', (t) async {
    start();
    await ctl().open(const Video(id: 'ccccccccccc', title: ''));
    await t.pump();
    expect(ctl().video!.title, 'Title of ccccccccccc');
    expect(app.lib.open.single.title, 'Title of ccccccccccc');
    expect(app.lib.history.single.video.title, 'Title of ccccccccccc');
    await stop(t);
  });

  testWidgets('a loud video is turned down, and a quiet one is left alone', (t) async {
    var loud = 6.0;
    start(
      answer: (id) => {
        ...player(id),
        'playerConfig': {
          'audioConfig': {'loudnessDb': loud},
        },
      },
    );
    await ctl().open(one);
    await t.pump();
    expect(e.level, closeTo(pow(10, -0.3), 0.001));
    app.lib.set((s) => s.even = false);
    ctl().choicesChanged();
    expect(e.level, 1);
    app.lib.set((s) => s.even = true);
    loud = -9;
    await ctl().open(two);
    await t.pump();
    expect(e.level, 1);
    await stop(t);
  });

  testWidgets('what comes next is announced, and can be stopped', (t) async {
    start();
    app.lib.queue.add(two);
    await ctl().open(one);
    await t.pump();
    e.at.value = 580;
    expect(ctl().coming.value, isNull);
    e.at.value = 595;
    expect(ctl().coming.value?.id, two.id);
    ctl().stay();
    e.at.value = 599.9;
    expect(ctl().coming.value, isNull);
    e.onEnd!();
    await t.pump(const Duration(seconds: 1));
    expect(ctl().video!.id, one.id);
    expect(ctl().over, isTrue);
    await stop(t);
  });

  testWidgets('a closed video takes its timer with it', (t) async {
    start();
    await ctl().open(one);
    ctl()
      ..setSleep(Sleep.time, minutes: 15)
      ..close();
    expect((ctl().sleep, ctl().sleepAt, ctl().at), (Sleep.off, null, 0));
    await stop(t);
  });

  testWidgets('a quality that does not work says so, and the old one stays', (t) async {
    start(
      answer: (id) => {
        ...player(id),
        'streamingData': {
          'expiresInSeconds': '21540',
          'hlsManifestUrl': 'https://manifest.googlevideo.com/x.m3u8',
          'adaptiveFormats': [
            for (final (mime, codec, more) in [
              ('video/mp4', 'avc1.64', {'width': 1280, 'height': 720}),
              ('audio/mp4', 'mp4a.40.2', <String, int>{}),
            ])
              {
                'itag': 1,
                'url': 'https://x.googlevideo.com/$codec',
                'mimeType': '$mime; codecs="$codec"',
                'bitrate': 1000,
                'initRange': {'start': '0', 'end': '10'},
                'indexRange': {'start': '11', 'end': '20'},
                ...more,
              },
          ],
        },
      },
    );
    await ctl().open(one);
    await t.pump();
    net = false;
    ctl().setQuality(720);
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 1700));
    expect(ctl().quality, isNull);
    expect(ctl().note.value, isNotNull);
    await stop(t);
  });
}
