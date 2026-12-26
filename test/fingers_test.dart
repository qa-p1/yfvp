import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfvp/core/failure.dart';
import 'package:yfvp/main.dart';
import 'package:yfvp/ui/app.dart';
import 'package:yfvp/ui/stage.dart';
import 'package:yfvp/youtube/extras.dart';
import 'package:yfvp/youtube/models.dart';

import 'support/fake.dart';

const id = 'abcdefghijk', other = 'bbbbbbbbbbb';

void main() {
  late FakeEngine e;
  late App app;

  Future<void> start(WidgetTester t) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    e = FakeEngine();
    app = fakeApp(
      fakeWeb(
        (r) => r.url.path.endsWith('/player')
            ? player(r.url.queryParameters['id']!)
            : r.url.path.startsWith('/youtubei')
            ? {'a': 1}
            : null,
      ),
      engine: e,
    );
    app.lib.set((s) => s.welcomed = true);
    await t.pumpWidget(Yfvp(app));
    await app.ctl.open(const Video(id: id, title: 'A video', seconds: 600));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(app.ctl.failure, isNull);
    expect(app.ctl.playing, isTrue);
  }

  Future<void> stop(WidgetTester t) async {
    expect(t.takeException(), isNull);
    app.ctl.dispose();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  }

  /// An animation begins with the first frame, so one long frame would only start it.
  Future<void> rest(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Offset middle(WidgetTester t) => t.getCenter(find.byType(Stage));

  testWidgets('hold plays twice as fast, letting go plays normally', (t) async {
    await start(t);
    final f = await t.startGesture(middle(t));
    await t.pump(const Duration(milliseconds: 500));
    expect(e.speed, 2);
    expect(find.textContaining('2×'), findsOneWidget);
    await f.up();
    await t.pump();
    expect(e.speed, 1);
    await stop(t);
  });

  testWidgets('hold and swipe up locks it, swipe down unlocks it', (t) async {
    await start(t);
    var f = await t.startGesture(middle(t));
    await t.pump(const Duration(milliseconds: 500));
    await f.moveBy(const Offset(0, -30));
    await f.moveBy(const Offset(0, -40));
    await f.up();
    await t.pump(const Duration(milliseconds: 100));
    expect(app.ctl.held, isTrue);
    expect(e.speed, 2);
    f = await t.startGesture(middle(t));
    await f.moveBy(const Offset(0, 20));
    await f.moveBy(const Offset(0, 40));
    await f.up();
    await t.pump(const Duration(milliseconds: 100));
    expect(app.ctl.held, isFalse);
    expect(e.speed, 1);
    expect(app.ctl.shown, isTrue, reason: 'this swipe only ends the speed, the page stays');
    await stop(t);
  });

  testWidgets('hold and slide sideways makes it finer', (t) async {
    await start(t);
    final f = await t.startGesture(middle(t));
    await t.pump(const Duration(milliseconds: 500));
    await f.moveBy(const Offset(65, 0));
    expect(e.speed, 2.25);
    await f.moveBy(const Offset(-190, 0));
    expect(e.speed, 1.5);
    await f.up();
    expect(e.speed, 1);
    await t.pump();
    await stop(t);
  });

  testWidgets('two taps jump ten seconds, and every further tap ten more', (t) async {
    await start(t);
    e.at.value = 100;
    final r = t.getRect(find.byType(Stage)), right = Offset(r.right - 40, r.center.dy);
    for (var i = 0; i < 4; i++) {
      await t.tapAt(right);
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(e.at.value, 130);
    await t.pump(const Duration(seconds: 1));
    await stop(t);
  });

  testWidgets('one tap shows the buttons, the next hides them', (t) async {
    await start(t);
    await t.pump(const Duration(seconds: 4));
    double seen() => t
        .widget<AnimatedOpacity>(find.descendant(of: find.byType(Stage), matching: find.byType(AnimatedOpacity)).first)
        .opacity;
    expect(seen(), 0);
    await t.tapAt(middle(t));
    await t.pump(const Duration(milliseconds: 400));
    expect(seen(), 1);
    await t.pump(const Duration(seconds: 4));
    expect(seen(), 0);
    await stop(t);
  });

  testWidgets('slide goes through the video and only lands when the finger lifts', (t) async {
    await start(t);
    await t.pump(const Duration(seconds: 4));
    e.at.value = 100;
    final f = await t.startGesture(middle(t));
    await f.moveBy(const Offset(20, 0));
    await f.moveBy(const Offset(120, 0));
    await t.pump();
    expect(e.at.value, 100);
    await f.up();
    await t.pump();
    expect(e.at.value, greaterThan(115));
    await stop(t);
  });

  testWidgets('swipe down makes it small, a tap opens it, a swipe sideways closes it', (t) async {
    await start(t);
    var f = await t.startGesture(middle(t));
    for (var i = 0; i < 12; i++) {
      await f.moveBy(const Offset(0, 30));
      await t.pump(const Duration(milliseconds: 16));
    }
    await f.up();
    await rest(t);
    expect(app.ctl.shown, isFalse);
    expect(app.ctl.playing, isTrue);
    expect(find.byIcon(PhFill.house).hitTestable(), findsOneWidget);
    await t.tap(find.text('A video').hitTestable().last);
    await rest(t);
    expect(app.ctl.shown, isTrue);
    app.ctl.show(false);
    await rest(t);
    await t.fling(find.text('A video').hitTestable().last, const Offset(260, 0), 1200);
    await rest(t);
    expect(app.ctl.video, isNull);
    await stop(t);
  });

  testWidgets('swipe up is the whole screen, and the lock keeps the fingers out', (t) async {
    await start(t);
    await t.fling(find.byType(Stage), const Offset(0, -120), 900);
    await t.pump(const Duration(milliseconds: 300));
    expect(app.ctl.full, isTrue);
    app.ctl.setLocked(true);
    final f = await t.startGesture(middle(t));
    await t.pump(const Duration(milliseconds: 600));
    expect(e.speed, 1);
    await f.up();
    app.ctl.setFull(false);
    await t.pump(const Duration(seconds: 1));
    await stop(t);
  });

  testWidgets('two fingers fill the screen', (t) async {
    await start(t);
    final m = middle(t);
    final a = await t.startGesture(m - const Offset(30, 0)),
        b = await t.startGesture(m + const Offset(30, 0), pointer: 9);
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await t.pump();
    expect(find.byWidgetPredicate((w) => w is Transform && w.transform.getMaxScaleOnAxis() > 2.5), findsWidgets);
    await a.up();
    await b.up();
    await t.pump(const Duration(milliseconds: 500));
    await stop(t);
  });

  testWidgets('keys of a computer', (t) async {
    await start(t);
    e.at.value = 100;
    await t.sendKeyEvent(LogicalKeyboardKey.keyL);
    expect(e.at.value, 110);
    await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(e.at.value, 95);
    await t.sendKeyEvent(LogicalKeyboardKey.digit5);
    expect(e.at.value, 300);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    expect(app.ctl.playing, isFalse);
    await t.pump();
    await stop(t);
  });

  testWidgets('a sponsor is skipped once, and going back into it plays it', (t) async {
    await start(t);
    app.ctl.parts = [const Part(20, 50, PartKind.sponsor)];
    e.at.value = 21;
    expect(e.at.value, 50);
    app.ctl.seek(25);
    e.at.value = 26;
    expect(e.at.value, 26, reason: 'whoever goes there wants to see it');
    await t.pump();
    await stop(t);
  });

  testWidgets('the queue goes on by itself, and the way back works', (t) async {
    await start(t);
    app.lib.queue.add(const Video(id: other, title: 'The next', seconds: 600));
    e.onEnd!();
    await t.pump(const Duration(seconds: 1));
    expect(app.ctl.video!.id, other);
    expect(app.lib.queue, isEmpty);
    app.ctl.previous();
    await t.pump(const Duration(seconds: 1));
    expect(app.ctl.video!.id, id);
    await stop(t);
  });

  testWidgets('a broken address is tried another way, three times, and then it says so', (t) async {
    await start(t);
    for (var i = 0; i < 3; i++) {
      e.onError!('403');
      await t.pump(const Duration(seconds: 1));
      expect(app.ctl.failure, isNull);
    }
    expect(e.said.where((x) => x == 'open').length, 4);
    e.onError!('403');
    await t.pump();
    expect(app.ctl.failure, isNotNull);
    await stop(t);
  });

  testWidgets('the buttons leave by themselves, also when it is paused', (t) async {
    await start(t);
    double seen() => t
        .widgetList<AnimatedOpacity>(find.descendant(of: find.byType(Stage), matching: find.byType(AnimatedOpacity)))
        .first
        .opacity;
    app.ctl.pause();
    await t.pump(const Duration(seconds: 4));
    expect(seen(), 0);
    await t.tapAt(middle(t));
    await t.pump(const Duration(milliseconds: 400));
    expect(seen(), 1);
    await t.pump(const Duration(seconds: 4));
    expect(seen(), 0);
    await stop(t);
  });

  testWidgets('the waiting sign goes when the video goes on', (t) async {
    await start(t);
    app.ctl.pause();
    await t.pump();
    app.ctl.play();
    e.waiting.value = true;
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    final sign = find.descendant(of: find.byType(Stage), matching: find.byType(CircularProgressIndicator));
    expect(sign, findsOneWidget);
    e.waiting.value = false;
    await t.pump();
    expect(sign, findsNothing);
    await stop(t);
  });

  testWidgets('it grows under the finger, and falls back when the finger does not mean it', (t) async {
    await start(t);
    final was = t.getSize(find.byType(Stage));
    final f = await t.startGesture(middle(t));
    await f.moveBy(const Offset(0, -20));
    await f.moveBy(const Offset(0, -18));
    await t.pump();
    expect(t.getSize(find.byType(Stage)).width, greaterThan(was.width));
    await f.up();
    await rest(t);
    expect(app.ctl.full, isFalse);
    expect(t.getSize(find.byType(Stage)), was);
    await stop(t);
  });

  testWidgets('the way to the whole screen and back is a movement, not a jump', (t) async {
    await start(t);
    final page = t.getSize(find.byType(Stage)).height, sizes = <double>[];
    await t.fling(find.byType(Stage), const Offset(0, -120), 900);
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 16));
      sizes.add(t.getSize(find.byType(Stage)).height);
    }
    expect(app.ctl.full, isTrue);
    expect(sizes.last, 844);
    expect(sizes.where((h) => h > page * 1.1 && h < 800).length, greaterThan(8));
    await t.pump(const Duration(seconds: 1));
    await t.fling(find.byType(Stage), const Offset(0, 160), 900);
    await rest(t);
    expect(app.ctl.full, isFalse);
    expect(t.getSize(find.byType(Stage)).height, page);
    await stop(t);
  });

  testWidgets('comments come first, and a download asks before it starts', (t) async {
    await start(t);
    expect(find.text('Comments'), findsOneWidget);
    double x(String s) => t.getCenter(find.text(s)).dx;
    expect(x('Comments') < x('Next') && x('Next') < x('Parts') && x('Parts') < x('Words'), isTrue);
    expect(find.textContaining('liked it'), findsNothing);
    await t.tap(find.text('Download'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(app.saver.part, isEmpty);
    expect(app.lib.saved, isEmpty);
    expect(find.text('Only sound'), findsOneWidget);
    Navigator.of(app.nav.currentContext!, rootNavigator: true).pop();
    await rest(t);
    await stop(t);
  });

  testWidgets('a tap beside the text and a scroll put the keyboard away', (t) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    app = fakeApp(fakeWeb((r) => null), engine: FakeEngine());
    app.lib
      ..set((s) => s.welcomed = true)
      ..searches.addAll([for (var i = 0; i < 20; i++) 'number $i']);
    await t.pumpWidget(Yfvp(app));
    app.tab.value = 1;
    await rest(t);
    final field = find.byType(EditableText).hitTestable();
    Future<void> write() async {
      await t.tap(field);
      await t.pump();
      expect(t.testTextInput.isVisible, isTrue);
    }

    await write();
    await t.tap(find.text('Look around'));
    await t.pump();
    expect(t.testTextInput.isVisible, isFalse);
    await write();
    await t.drag(find.text('Recent'), const Offset(0, -200));
    await t.pump();
    expect(t.testTextInput.isVisible, isFalse);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });

  testWidgets('a video that waits for ever is opened again where it was, and goes on doing so', (t) async {
    await start(t);
    for (var i = 0; i < 10; i++) {
      e.at.value = 111.0 + i;
      await t.pump(const Duration(seconds: 1));
    }
    e.said.clear();
    e.waiting.value = true;
    for (var i = 0; i < 400; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(e.said.where((x) => x == 'open').length, greaterThanOrEqualTo(8));
    expect(e.source!.start, 120);
    e.waiting.value = false;
    for (var i = 0; i < 40; i++) {
      e.at.value += 1;
      await t.pump(const Duration(seconds: 1));
    }
    expect(app.ctl.failure, isNull);
    expect(app.ctl.playing, isTrue);
    await stop(t);
  });

  testWidgets('without internet it says so, and plays by itself when it is back', (t) async {
    var net = true;
    e = FakeEngine();
    app = fakeApp(
      fakeWeb((r) {
        if (!net) throw const SocketException('gone');
        return r.url.path.endsWith('/player')
            ? player(r.url.queryParameters['id']!)
            : r.url.path.startsWith('/youtubei')
            ? {'a': 1}
            : null;
      }),
      engine: e,
    );
    app.lib.set((s) => s.welcomed = true);
    await t.pumpWidget(Yfvp(app));
    net = false;
    unawaited(app.ctl.open(const Video(id: id, title: 'A video', seconds: 600)));
    for (var i = 0; i < 20 && app.ctl.failure == null; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(app.ctl.failure?.kind, Trouble.offline);
    net = true;
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(app.ctl.failure, isNull);
    expect(app.ctl.playing, isTrue);
    await stop(t);
  });

  testWidgets('ten videos opened one after another: the last one plays', (t) async {
    await start(t);
    for (var i = 0; i < 10; i++) {
      unawaited(app.ctl.open(Video(id: 'video00000$i', title: 'Video $i', seconds: 600)));
      await t.pump(const Duration(milliseconds: 30));
    }
    await t.pump(const Duration(seconds: 2));
    expect(app.ctl.video!.id, 'video000009');
    expect(app.ctl.loading, isFalse);
    expect(app.ctl.playing, isTrue);
    await stop(t);
  });
}
