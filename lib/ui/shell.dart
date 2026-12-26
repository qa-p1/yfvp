import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../pages/home.dart';
import '../pages/library.dart';
import '../pages/search.dart';
import '../pages/watch.dart';
import '../pages/you.dart';
import '../player/ctl.dart';
import '../system/desk.dart';
import '../youtube/links.dart';
import 'app.dart';
import 'arrivals.dart';
import 'bits.dart';
import 'brand.dart';
import 'glow.dart';
import 'keyboard_away.dart';
import 'menu.dart';
import 'sheets.dart';
import 'small_window.dart';
import 'stage.dart';

/// The frame of the app: five pages, the bar or the sidebar, and over all of it the player, which is either a page or a small bar.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with TickerProviderStateMixin, WidgetsBindingObserver {
  /// 1: the watch page. 0: the small bar.
  late final _open = AnimationController(vsync: this, duration: YfMotion.standard, value: 0);
  final _stage = GlobalKey(), _pic = GlobalKey();
  final _search = FocusNode(), _keys = FocusNode();
  final _pages = KeyboardAwayOnPages();

  /// 1: the video fills the screen. 0: it stands on its page.
  late final _grow = AnimationController(vsync: this, value: 0);

  /// How far a finger has pulled it up to the whole screen, or down from there.
  late final _lift = AnimationController.unbounded(vsync: this, value: 0);

  /// 1: something stands beside the video on the whole screen.
  late final _aside = AnimationController(vsync: this, value: 0);
  Beside _beside = Beside.parts;
  bool _besideOn = false;
  bool _turning = false, _leftSideways = false;
  Rect? _rest, _told;
  double _away = 0;
  double _h = 1;
  bool _shown = false, _full = false, _dragging = false, _awake = false, _byTurning = false;
  Timer? _turnTimer;

  /// The size before yfvp became a small window. The pages keep it, so they are as they were when it is large again.
  Size _size = Size.zero;
  bool _tiny = false, _over = false;
  late bool _glow = ctl.set.glow;

  App get app => context.app;
  Ctl get ctl => app.ctl;

  /// A phone turns its whole screen for a video. A tablet or a computer has room as it is.
  bool get _phone => (Platform.isIOS || Platform.isAndroid) && MediaQuery.sizeOf(context).shortestSide < 600;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ctl.addListener(_changed);
      app.lib.addListener(_chosen);
      _directions();
      app.saver.goOn();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _turnTimer?.cancel();
    _open.dispose();
    _grow.dispose();
    _lift.dispose();
    _aside.dispose();
    _search.dispose();
    _keys.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive) {
      app.lib.settle();
      unawaited(app.store.flush());
    }
    if (s == AppLifecycleState.resumed) app.saver.goOn();
  }

  @override
  void didChangeMetrics() {
    // The phone was turned: the whole screen, or back from it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_phone || _turning || !ctl.shown || ctl.video == null) return;
      final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
      if (wide && !ctl.full) {
        _byTurning = true;
        ctl.setFull(true);
      } else if (!wide && ctl.full && !_tall && _byTurning) {
        _byTurning = false;
        ctl.setFull(false);
      }
    });
  }

  bool get _tall => ctl.size.height > ctl.size.width && !ctl.size.isEmpty;

  /// Of the library only the glow matters here.
  void _chosen() {
    if (!mounted || ctl.set.glow == _glow) return;
    setState(() => _glow = ctl.set.glow);
  }

  void _changed() {
    if (!mounted) return;
    if (ctl.tiny != _tiny) {
      _tiny = ctl.tiny;
      // A sheet would lie over the small picture.
      if (_tiny) Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
      if (_tiny && Desk.here && ctl.full) ctl.setFull(false);
      if (!_tiny && ctl.video != null) ctl.show(true);
    }
    if (_tiny) {
      if (app.device case final Desk d) d.reshape(ctl.size);
    }
    if (ctl.shown != _shown) {
      _shown = ctl.shown;
      _away = 0;
      // The keys belong to the player now, and the keyboard of a phone goes away.
      if (_shown) _keys.requestFocus();
      _settle(_shown ? 1 : 0);
      _directions();
    }
    if (ctl.full != _full) {
      _full = ctl.full;
      if (_turning || _byTurning || context.yfCalm) {
        _grow.value = _full ? 1 : 0;
        _lift.value = 0;
      } else {
        _spring(_grow, _full ? 1 : 0);
        _spring(_lift, 0);
      }
      _leftSideways = !_full && (ctl.engine?.sideways.value ?? false);
      _directions(justLeft: !_full);
      unawaited(app.device.setFull(_full));
      unawaited(SystemChrome.setEnabledSystemUIMode(_full ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge));
    }
    if (ctl.beside case final b?) _beside = b;
    if ((ctl.beside != null) != _besideOn) {
      _besideOn = ctl.beside != null;
      // On the way back to the page there is nothing beside the video any more.
      context.yfCalm || !_full ? _aside.value = _besideOn ? 1 : 0 : _spring(_aside, _besideOn ? 1 : 0);
    }
    if (_full && !_byTurning && !_turning && (ctl.engine?.sideways.value ?? false)) {
      // Held sideways now, so holding it upright again leads back to the page.
      _byTurning = true;
      _directions();
    }
    // Left while it was held sideways: it stays on the page until the phone was upright once.
    if (_leftSideways && !(ctl.engine?.sideways.value ?? false)) {
      _leftSideways = false;
      _directions();
    }
    final awake = ctl.playing && ctl.shown && !ctl.listening;
    if (awake != _awake) {
      _awake = awake;
      if (!Platform.isIOS) unawaited(WakelockPlus.toggle(enable: awake).catchError((_) {}));
    }
    setState(() {});
  }

  void _directions({bool justLeft = false}) {
    if (!mounted || !_phone) return;
    _turnTimer?.cancel();
    const up = [DeviceOrientation.portraitUp],
        side = [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight];
    final free = ctl.set.rotate && !_leftSideways && ctl.shown && ctl.video != null;
    if (ctl.full && !_tall) {
      SystemChrome.setPreferredOrientations(_way ?? (_byTurning && ctl.set.rotate ? [...up, ...side] : side));
    } else if (free && !justLeft && !ctl.full) {
      SystemChrome.setPreferredOrientations([...up, ...side]);
    } else {
      SystemChrome.setPreferredOrientations(up);
      // Somebody who leaves the whole screen still holds the phone sideways for a moment.
      if (free && justLeft)
        _turnTimer = Timer(const Duration(milliseconds: 2500), () => mounted ? _directions() : null);
    }
  }

  /// The one way the screen has to turn, while the picture flies there.
  List<DeviceOrientation>? _way;

  Future<void> _toggleFull() async {
    if (_turning) return;
    final e = ctl.engine, on = !ctl.full;
    if (!_phone || _tall || context.yfCalm || e == null || !e.canTurn) {
      _byTurning = false;
      ctl.setFull(on);
      return;
    }
    // An iPhone turns its whole screen, and an app that draws itself jumps while it does. So the picture is lifted out of the
    // page, moves by itself, and is put back when everything below it has its new shape.
    _turning = true;
    final way = await e.turnBegin(full: on).catchError((_) => null);
    if (!mounted) return;
    _byTurning = false;
    _way = on && way != null
        ? [way == 'left' ? DeviceOrientation.landscapeLeft : DeviceOrientation.landscapeRight]
        : null;
    ctl.setFull(on);
    final until = DateTime.now().add(const Duration(milliseconds: 900));
    while (mounted &&
        (MediaQuery.orientationOf(context) == Orientation.landscape) != on &&
        DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    if (!mounted) return;
    setState(() {});
    // Two more pictures, so that the new shape is really on the screen.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    setState(() {});
    await WidgetsBinding.instance.endOfFrame;
    await e.turnEnd().catchError((_) {});
    _turning = false;
    _way = null;
    if (mounted) _directions(justLeft: !on);
  }

  void _spring(AnimationController c, double to, [double speed = 0]) => c.animateWith(
    SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 300, damping: 31),
      c.value,
      to,
      speed,
      snapToEnd: true,
      tolerance: Tolerance(distance: to == 0 && c == _lift ? 0.5 : 0.001, velocity: 0.01),
    ),
  );

  void _lifted(double dy) => _lift.value = dy;

  void _liftEnd(double way, double speed) {
    if (ctl.full ? way > 60 || speed > 600 : way < -46 || speed < -600) {
      _toggleFull();
    } else {
      _spring(_lift, 0);
    }
  }

  /// The system has to know where the picture stands, for when the phone itself is turned.
  void _tellRest() {
    final e = ctl.engine;
    if (e == null || !e.canTurn && _told == null) return;
    final r = ctl.shown && ctl.video != null && _phone && !_tall ? _rest : null;
    if (r == _told) return;
    _told = r;
    unawaited(e.turnRest(r).catchError((_) {}));
  }

  void _settle(double to, [double speed = 0]) {
    if (context.yfCalm) {
      _open.value = to;
      return;
    }
    _open.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 420, damping: 40),
        _open.value,
        to,
        speed,
        snapToEnd: true,
      ),
    );
  }

  void _drag(double dy) {
    _dragging = true;
    _open.value = (1 - dy / (_h * 0.72)).clamp(0, 1);
  }

  void _dragEnd(double v) {
    if (!_dragging && v >= 0) return;
    _dragging = false;
    if (v > 500 || (_open.value < 0.72 && v > -300)) {
      _shown = false;
      _settle(0, -v / _h);
      ctl.show(false);
      _directions();
    } else {
      _settle(1);
    }
  }

  // Keys, for computers and for keyboards beside a tablet.
  KeyEventResult _key(FocusNode n, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final focus = FocusManager.instance.primaryFocus?.context;
    final typing =
        focus != null && (focus.widget is EditableText || focus.findAncestorWidgetOfExactType<EditableText>() != null);
    final k = e.logicalKey, hw = HardwareKeyboard.instance, cmd = hw.isControlPressed || hw.isMetaPressed;
    if (cmd && k == LogicalKeyboardKey.keyK || (!typing && k == LogicalKeyboardKey.slash)) {
      ctl.show(false);
      app.nav.currentState?.popUntil((r) => r.isFirst);
      app.tab.value = 1;
      _search.requestFocus();
      return KeyEventResult.handled;
    }
    if (cmd && !typing && k == LogicalKeyboardKey.keyV) {
      unawaited(_paste());
      return KeyEventResult.handled;
    }
    if (typing || cmd) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.escape) {
      if (ctl.tiny) {
        unawaited(ctl.engine?.setSmall(false));
      } else if (ctl.beside != null) {
        ctl.closeBeside();
      } else if (ctl.full) {
        ctl.setFull(false);
      } else if (ctl.shown) {
        ctl.show(false);
      } else {
        app.nav.currentState?.maybePop();
      }
      return KeyEventResult.handled;
    }
    if (ctl.video == null) return KeyEventResult.ignored;
    final shift = hw.isShiftPressed;
    final digit = k.keyId - LogicalKeyboardKey.digit0.keyId;
    if (digit >= 0 && digit <= 9 && !shift) {
      ctl.seek(ctl.length * digit / 10);
      return KeyEventResult.handled;
    }
    void sound(double by) {
      final l = (ctl.set.level + by).clamp(0.0, ctl.engine?.loudest ?? 1.0);
      ctl.setLevel(l);
      ctl.say('Sound ${(l * 100).round()}%');
    }

    final did = switch (k) {
      LogicalKeyboardKey.space || LogicalKeyboardKey.keyK => ctl.toggle,
      LogicalKeyboardKey.keyJ => () => ctl.jump(-10),
      LogicalKeyboardKey.keyL => () => ctl.jump(10),
      LogicalKeyboardKey.arrowLeft => () => ctl.jump(-5),
      LogicalKeyboardKey.arrowRight => () => ctl.jump(5),
      LogicalKeyboardKey.arrowUp when ctl.full => () => sound(0.05),
      LogicalKeyboardKey.arrowDown when ctl.full => () => sound(-0.05),
      LogicalKeyboardKey.keyF => () {
        if (!ctl.shown) ctl.show(true);
        _toggleFull();
      },
      LogicalKeyboardKey.keyI when Desk.here && shift => () => unawaited(ctl.engine?.setSmall(!ctl.tiny)),
      LogicalKeyboardKey.keyI => () => ctl.show(!ctl.shown),
      LogicalKeyboardKey.keyC => ctl.toggleCaptions,
      LogicalKeyboardKey.keyN when shift => ctl.next,
      LogicalKeyboardKey.keyP when shift => ctl.previous,
      LogicalKeyboardKey.keyM => () {
        final off = ctl.set.level > 0;
        ctl.setLevel(off ? 0 : 1);
      },
      LogicalKeyboardKey.greater => () => _faster(0.25),
      LogicalKeyboardKey.less => () => _faster(-0.25),
      LogicalKeyboardKey.period when !ctl.playing => () => ctl.jump(1 / 30),
      LogicalKeyboardKey.comma when !ctl.playing => () => ctl.jump(-1 / 30),
      _ => null,
    };
    if (did == null) return KeyEventResult.ignored;
    did();
    return KeyEventResult.handled;
  }

  /// A copied address plays without going to the search first.
  Future<void> _paste() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (Goal.of(t) == null) return ctl.say('There is no YouTube address to paste.');
    await arrive(app, [t]);
  }

  void _faster(double by) {
    ctl.setSpeed(ctl.speed + by);
    ctl.say(speedText(ctl.speed));
  }

  static const _items = [
    YfNavItem(Ph.house, 'Home'),
    YfNavItem(Ph.magnifyingGlass, 'Search'),
    YfNavItem(Ph.squaresFour, 'Open'),
    YfNavItem(Ph.books, 'Library'),
    YfNavItem(Ph.user, 'You'),
  ];
  static const _filled = [PhFill.house, Ph.magnifyingGlass, PhFill.squaresFour, PhFill.books, PhFill.user];

  void _tab(int i) {
    final nav = app.nav.currentState;
    if (_search.hasFocus) _search.unfocus();
    if (app.tab.value == i && !ctl.shown && !(nav?.canPop() ?? false)) app.again.value++;
    nav?.popUntil((r) => r.isFirst);
    ctl.show(false);
    app.tab.value = i;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (did) return;
        if (ctl.beside != null) {
          ctl.closeBeside();
        } else if (ctl.full) {
          _toggleFull();
        } else if (ctl.shown) {
          ctl.show(false);
        } else if (app.nav.currentState?.canPop() ?? false) {
          app.nav.currentState!.pop();
        } else if (app.tab.value != 0) {
          app.tab.value = 0;
        } else {
          unawaited(app.device.home().then((done) => done ? null : SystemNavigator.pop()));
        }
      },
      child: _dropped(
        Focus(
          focusNode: _keys,
          autofocus: true,
          onKeyEvent: _key,
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            body: LayoutBuilder(
              builder: (context, c) {
                // Android makes the window small a moment before it says so.
                final tiny = ctl.video != null && (ctl.tiny || Platform.isAndroid && c.biggest.shortestSide < 190);
                if (!tiny || _size.isEmpty) _size = c.biggest;
                final size = _size;
                _h = size.height;
                final wide = size.width >= YfSize.wide, pad = MediaQuery.viewPaddingOf(context);
                final pages = ValueListenableBuilder(
                  valueListenable: app.tab,
                  builder: (context, tab, _) => NavigatorPopHandler(
                    child: Navigator(
                      key: app.nav,
                      observers: [_pages],
                      onGenerateRoute: (_) => MaterialPageRoute<void>(
                        builder: (_) => ValueListenableBuilder(
                          valueListenable: app.tab,
                          builder: (_, tab, _) => Scaffold(
                            resizeToAvoidBottomInset: false,
                            body: IndexedStack(
                              index: tab,
                              children: [
                                const HomePage(),
                                SearchPage(focus: _search),
                                const TabsPage(),
                                const LibraryPage(),
                                const YouPage(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                final barBottom = (pad.bottom > 0 ? pad.bottom - 6 : 0) + 14.0;
                if (tiny) {
                  return ColoredBox(
                    color: Colors.black,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // The pages wait unseen, in the size they had.
                        Offstage(
                          child: OverflowBox(
                            minWidth: size.width,
                            maxWidth: size.width,
                            minHeight: size.height,
                            maxHeight: size.height,
                            child: MediaQuery(
                              data: MediaQuery.of(context).copyWith(size: size),
                              child: TickerMode(enabled: false, child: pages),
                            ),
                          ),
                        ),
                        _stageOf(wide: false, mini: true),
                        if (Desk.here) const SmallWindow(),
                      ],
                    ),
                  );
                }
                return _Drop(
                  on: _over,
                  child: Stack(
                    // Without it an empty child would shrink the whole app to nothing.
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(
                        child: wide
                            ? Row(
                                children: [
                                  _Under(
                                    of: Listenable.merge([_grow, _lift]),
                                    covered: () => _whole,
                                    child: ValueListenableBuilder(
                                      valueListenable: app.tab,
                                      builder: (_, tab, _) => _Side(tab: tab, onTab: _tab),
                                    ),
                                  ),
                                  Expanded(
                                    child: _Under(of: _open, covered: () => _page, child: pages),
                                  ),
                                ],
                              )
                            : _Under(of: _open, covered: () => _page, child: pages),
                      ),
                      // What scrolls under the bar gets quieter, so that the bar stays easy to read.
                      if (!wide)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: barBottom + 58 + (ctl.video != null ? 110 : 44),
                          child: _Under(
                            of: _open,
                            covered: () => _page,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: const [0, 0.55, 1],
                                    colors: [p.bg.withValues(alpha: 0), p.bg.withValues(alpha: 0.82), p.bg],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (!wide)
                        AnimatedBuilder(
                          animation: _open,
                          builder: (_, child) => Positioned(
                            left: 14,
                            right: 14,
                            bottom: barBottom - _open.value * 130,
                            child: _Under(
                              of: _open,
                              covered: () => _page,
                              child: ValueListenableBuilder(
                                valueListenable: app.tab,
                                builder: (_, tab, _) => _Bar(tab: tab, onTab: _tab),
                              ),
                            ),
                          ),
                        ),
                      if (ctl.video != null) ..._player(context, size, wide, pad, barBottom),
                      if (!ctl.shown)
                        Positioned(
                          left: 14,
                          right: 14,
                          bottom: wide ? 26 : barBottom + 68 + (ctl.video != null ? 74 : 0),
                          child: Center(child: NoteBar(ctl.note)),
                        ),
                    ],
                  ),
                );
              },
            ),
            backgroundColor: p.bg,
          ),
        ),
      ),
    );
  }

  /// Files and addresses that are pulled onto the window of a computer.
  Widget _dropped(Widget child) => !Desk.here
      ? child
      : DropTarget(
          onDragEntered: (_) => setState(() => _over = true),
          onDragExited: (_) => setState(() => _over = false),
          onDragDone: (d) {
            setState(() => _over = false);
            final paths = [for (final f in d.files) f.path];
            final links = LineSplitter.split(d.rawText ?? '').where((l) => l.startsWith('http')).toList();
            unawaited(arrive(app, paths.isEmpty ? links : paths));
          },
          child: child,
        );

  /// The page of the video lies over all others, or the video over everything. What is below is not seen then.
  bool get _page => ctl.video != null && ctl.shown && _open.value >= 1;
  bool get _whole => ctl.video != null && ctl.full && _grow.value >= 1 && _lift.value == 0 && !_turning;

  List<Widget> _player(BuildContext context, Size s, bool wide, EdgeInsets pad, double barBottom) {
    final p = context.yf, full = ctl.full, glow = ctl.set.glow && !ctl.video!.mine;
    const side = 356.0;
    final left = wide ? YfSize.sidebar : 0.0, top = wide ? 14.0 : pad.top;
    final ar = ctl.size.isEmpty ? 16 / 9 : ctl.size.aspectRatio;
    // The room for the picture: an upright video gets more of it, but never the whole page.
    final roomW = wide ? s.width - left - side - 28 : s.width;
    final double roomH = (roomW / ar).clamp(
      min<double>(roomW * 9 / 21, s.height * 0.5),
      wide ? s.height * 0.68 : s.height * 0.56,
    );
    final page = Rect.fromLTWH(left + (wide ? 14 : 0), top, roomW, wide ? min<double>(roomH, roomW * 9 / 16) : roomH);
    if (s.height > s.width) _rest = page;
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _tellRest() : null);
    // Beside the video on a wide screen, below it on an upright one.
    final lying = s.width > s.height;
    final asideW = (s.width * 0.4).clamp(300.0, 420.0) + pad.right, asideH = s.height * 0.56;
    Rect big() {
      final a = _aside.value;
      final whole = lying
          ? Rect.fromLTWH(0, 0, s.width - asideW * a, s.height)
          : Rect.fromLTWH(0, 0, s.width, s.height - asideH * a);
      final r = Rect.lerp(page, whole, _grow.value)!, dy = _lift.value;
      if (dy == 0) return r;
      // Up from the page it grows, down from the whole screen it shrinks, and it always stays under the finger.
      final k = (dy.abs() / (s.height * 0.45)).clamp(0.0, 1.0), scale = dy < 0 ? 1 + k * 0.16 : 1 - k * 0.34;
      return Rect.fromCenter(
        center: r.center + Offset(0, dy * (dy < 0 ? 0.35 : 0.6)),
        width: r.width * scale,
        height: r.height * scale,
      );
    }

    final bar = wide
        ? Rect.fromLTWH(s.width - 360, s.height - 86, 340, 66)
        : Rect.fromLTWH(14, s.height - barBottom - 58 - 74, s.width - 28, 66);
    final small = Rect.fromLTWH(bar.left + 7, bar.top + 7, 92, 52);
    return [
      // The page behind and below the video.
      AnimatedBuilder(
        animation: Listenable.merge([_open, _lift, _grow]),
        builder: (context, child) {
          final t = _open.value, up = ctl.full ? 0.0 : (-_lift.value / (s.height * 0.3)).clamp(0.0, 1.0);
          if (t < 0.01 && !ctl.shown) return const SizedBox();
          return Positioned(
            left: left,
            right: 0,
            top: (1 - t) * s.height * 0.5 + up * 70,
            height: s.height,
            child: IgnorePointer(
              ignoring: t < 0.9,
              child: Opacity(
                opacity: Curves.easeOut.transform(((t - 0.25) / 0.75).clamp(0, 1)) * (1 - up * 0.75),
                child: child,
              ),
            ),
          );
        },
        child: _Under(
          of: Listenable.merge([_grow, _lift]),
          covered: () => _whole,
          child: ColoredBox(
            color: p.bg,
            child: Stack(
              children: [
                if (glow) const Positioned.fill(child: Glow()),
                if (wide) ...[
                  Positioned(
                    left: 0,
                    right: side + 14,
                    top: page.bottom,
                    bottom: 0,
                    child: Glow.through(context, on: glow, child: const WatchBody(only: true)),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: side,
                    child: Glow.through(context, on: glow, child: const WatchBody(only: false)),
                  ),
                ] else
                  Positioned.fill(
                    top: page.bottom,
                    child: Glow.through(context, on: glow, child: const WatchBody()),
                  ),
              ],
            ),
          ),
        ),
      ),
      // Behind the whole screen there is nothing but black.
      AnimatedBuilder(
        animation: _grow,
        builder: (_, _) => _grow.value < 0.01
            ? const SizedBox()
            : Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(color: Colors.black.withValues(alpha: _grow.value.clamp(0, 1))),
                ),
              ),
      ),
      // The small bar. It follows the finger to the side, and goes when it is far enough.
      AnimatedBuilder(
        animation: _open,
        builder: (context, child) => Positioned.fromRect(
          rect: bar.shift(Offset(_away, _open.value * 60)),
          child: IgnorePointer(
            ignoring: _open.value > 0.1,
            child: Opacity(
              opacity: (1 - _open.value * 4).clamp(0, 1) * (1 - _away.abs() / s.width).clamp(0, 1),
              child: child,
            ),
          ),
        ),
        // The bar is as high as it is, so very large letters stop growing here.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: _Mini(
            onOpen: () => ctl.show(true),
            onSide: (d) => setState(() => _away += d),
            onSideEnd: (v) {
              if (_away.abs() > bar.width * 0.35 || v.abs() > 900) {
                ctl.close();
              }
              setState(() => _away = 0);
            },
            onUp: (d) => _open.value = (_open.value - d / (_h * 0.7)).clamp(0, 1),
            onUpEnd: (v) {
              if (v < -300 || _open.value > 0.25) {
                ctl.show(true);
                _settle(1);
              } else {
                _settle(0);
              }
            },
          ),
        ),
      ),
      AnimatedBuilder(
        animation: Listenable.merge([_open, _grow, _lift, _aside]),
        builder: (context, child) {
          final t = full ? 1.0 : _open.value;
          final r = Rect.lerp(small, big(), t)!;
          return Positioned.fromRect(
            rect: t < 0.02 ? r.shift(Offset(_away, 0)) : r,
            child: IgnorePointer(
              ignoring: t < 0.5,
              child: Opacity(
                opacity: t < 0.02 ? (1 - _away.abs() / s.width).clamp(0, 1) : 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    lerpDouble(14, wide ? YfRadii.card * (1 - _grow.value).clamp(0, 1) : 0, t)!,
                  ),
                  child: child,
                ),
              ),
            ),
          );
        },
        // The edge of the screen is not beside the video any more then.
        child: MediaQuery.removePadding(
          context: context,
          removeRight: lying && ctl.beside != null,
          removeBottom: !lying && ctl.beside != null,
          child: _stageOf(wide: wide, mini: !ctl.shown && !_dragging),
        ),
      ),
      AnimatedBuilder(
        animation: _aside,
        builder: (context, child) {
          final a = _aside.value;
          if (a < 0.002 || !ctl.full) return const SizedBox();
          return lying
              ? Positioned(left: s.width - asideW * a, top: 0, bottom: 0, width: asideW, child: child!)
              : Positioned(left: 0, right: 0, top: s.height - asideH * a, height: asideH, child: child!);
        },
        child: GestureDetector(
          onHorizontalDragUpdate: lying ? (d) => _aside.value = (_aside.value - d.delta.dx / asideW).clamp(0, 1) : null,
          onHorizontalDragEnd: lying
              ? (d) {
                  final v = d.velocity.pixelsPerSecond.dx;
                  if (v > 400 || _aside.value < 0.6 && v > -400) {
                    ctl.closeBeside();
                  } else {
                    _spring(_aside, 1);
                  }
                }
              : null,
          child: Theme(
            data: darkLook,
            child: ColoredBox(
              color: yfvp.dark.bg,
              child: Padding(
                padding: EdgeInsets.only(right: lying ? pad.right : 0),
                child: BesidePanel(_beside),
              ),
            ),
          ),
        ),
      ),
    ];
  }

  Widget _stageOf({required bool wide, required bool mini}) => Stage(
    key: _stage,
    video: KeyedSubtree(key: _pic, child: ctl.engine?.view() ?? const SizedBox()),
    mini: mini,
    wide: wide,
    onDrag: _drag,
    onDragEnd: _dragEnd,
    onLift: _lifted,
    onLiftEnd: _liftEnd,
    onFull: _toggleFull,
    onSmall: () => ctl.show(false),
  );
}

/// Something that lies wholly under something else now and then. It keeps its place and its state, but is not drawn and does not
/// move while nobody can see it.
class _Under extends StatelessWidget {
  const _Under({required this.of, required this.covered, required this.child});
  final Listenable of;
  final bool Function() covered;
  final Widget child;

  @override
  Widget build(BuildContext context) => Picked<bool>(
    of: of,
    pick: covered,
    builder: (_, on, child) => Offstage(
      offstage: on,
      child: TickerMode(enabled: !on, child: child!),
    ),
    child: child,
  );
}

/// Shows that yfvp takes what is held over it.
class _Drop extends StatelessWidget {
  const _Drop({required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: on ? 1 : 0,
            duration: context.yfCalm ? Duration.zero : YfMotion.quick,
            child: ColoredBox(
              color: p.bg.withValues(alpha: 0.88),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 14,
                  children: [
                    Icon(Ph.filmStrip, size: 44, color: p.ink),
                    Text('Drop it to play', style: YfType.title.copyWith(color: p.ink)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini({
    required this.onOpen,
    required this.onSide,
    required this.onSideEnd,
    required this.onUp,
    required this.onUpEnd,
  });
  final VoidCallback onOpen;
  final ValueChanged<double> onSide, onSideEnd, onUp, onUpEnd;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, ctl = app.ctl, v = ctl.video!;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onOpen,
      onHorizontalDragUpdate: (d) => onSide(d.delta.dx),
      onHorizontalDragEnd: (d) => onSideEnd(d.velocity.pixelsPerSecond.dx),
      onVerticalDragUpdate: (d) => onUp(d.delta.dy),
      onVerticalDragEnd: (d) => onUpEnd(d.velocity.pixelsPerSecond.dy),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Color(0x330C0E12), blurRadius: 26, offset: Offset(0, 8))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(109, 7, 4, 7),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            app.rules.title(v),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: YfType.strong.copyWith(fontSize: 14, color: p.ink),
                          ),
                          Picked<String>(
                            of: ctl.engine?.at ?? ctl,
                            pick: () =>
                                ctl.failure?.say ?? (v.live ? 'Live' : '${clock(ctl.at)} of ${clock(ctl.length)}'),
                            builder: (_, text, _) => Text(
                              text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: YfType.numberSmall.copyWith(color: p.inkSoft),
                            ),
                          ),
                        ],
                      ),
                    ),
                    YfIconButton(
                      icon: ctl.playing ? PhFill.pause : PhFill.play,
                      label: ctl.playing ? 'Pause' : 'Play',
                      onTap: ctl.toggle,
                    ),
                    YfIconButton(icon: Ph.x, label: 'Close', onTap: ctl.close),
                  ],
                ),
              ),
              Align(
                alignment: Alignment.bottomLeft,
                child: ListenableBuilder(
                  listenable: ctl.engine?.at ?? ctl,
                  builder: (_, _) => FractionallySizedBox(
                    widthFactor: ctl.length <= 0 ? 0 : (ctl.at / ctl.length).clamp(0, 1),
                    child: Container(height: 4, color: p.accent),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.tab, required this.onTab});
  final int tab;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app;
    return Container(
      height: 58,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [BoxShadow(color: Color(0x290C0E12), blurRadius: 26, offset: Offset(0, 8))],
      ),
      child: Row(
        children: [
          for (final (i, it) in _ShellState._items.indexed)
            Expanded(
              child: YfPress(
                onTap: () => onTab(i),
                label: it.label,
                radius: 18,
                selected: tab == i,
                color: tab == i ? p.accentSoft : null,
                child: Stack(
                  children: [
                    Center(
                      child: Icon(
                        tab == i ? _ShellState._filled[i] : it.icon,
                        size: 25,
                        color: tab == i ? p.accentText : p.inkSoft,
                      ),
                    ),
                    if (i == 2)
                      ListenableBuilder(
                        listenable: app.lib,
                        builder: (_, _) => app.lib.open.isEmpty
                            ? const SizedBox()
                            : Align(
                                alignment: const Alignment(0.55, -0.75),
                                child: Container(
                                  height: 16,
                                  constraints: const BoxConstraints(minWidth: 17),
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(8)),
                                  child: Text(
                                    '${app.lib.open.length}',
                                    textAlign: TextAlign.center,
                                    style: YfType.small
                                        .weight(700)
                                        .copyWith(fontSize: 11, height: 1.45, color: p.onAccent),
                                  ),
                                ),
                              ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({required this.tab, required this.onTab});
  final int tab;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app;
    return SizedBox(
      width: YfSize.sidebar,
      child: SafeArea(
        right: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([app.lib, app.ctl]),
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(14, 20, 10, 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 0, 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: YfWordmark('yfvp', live: app.ctl.playing),
                ),
              ),
              for (final (i, it) in _ShellState._items.indexed)
                YfPress(
                  onTap: () => onTab(i),
                  radius: 14,
                  selected: tab == i,
                  color: tab == i && !app.ctl.shown ? p.accent : null,
                  child: SizedBox(
                    height: 44,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      child: Row(
                        spacing: 11,
                        children: [
                          Icon(it.icon, size: 19, color: tab == i && !app.ctl.shown ? p.onAccent : p.ink),
                          Expanded(
                            child: Text(
                              it.label == 'Open' ? 'Open videos' : it.label,
                              style: YfType.strong.copyWith(
                                fontSize: 14,
                                color: tab == i && !app.ctl.shown ? p.onAccent : p.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (app.lib.follows.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 16, 0, 6),
                  child: Text('Following', style: YfType.caption.copyWith(color: p.inkSoft)),
                ),
              for (final c in app.lib.follows.take(40))
                YfPress(
                  onTap: () => openChannel(context, c.id, name: c.name, avatar: c.avatar),
                  radius: 14,
                  child: SizedBox(
                    height: 42,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        spacing: 10,
                        children: [
                          Avatar(name: c.name, url: c.avatar, size: 24),
                          Expanded(
                            child: Text(
                              c.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: YfType.strong.copyWith(fontSize: 14, color: p.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
