import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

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
import 'app.dart';
import 'bits.dart';
import 'menu.dart';
import 'sheets.dart';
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
  double _away = 0;
  double _h = 1;
  bool _shown = false, _full = false, _dragging = false, _awake = false, _byTurning = false;
  Timer? _turnTimer;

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
      _directions();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _turnTimer?.cancel();
    _open.dispose();
    _search.dispose();
    _keys.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive) unawaited(app.store.flush());
  }

  @override
  void didChangeMetrics() {
    // The phone was turned: the whole screen, or back from it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_phone || !ctl.shown || ctl.video == null) return;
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

  void _changed() {
    if (!mounted) return;
    if (ctl.shown != _shown) {
      _shown = ctl.shown;
      _away = 0;
      _shown ? FocusManager.instance.primaryFocus?.unfocus() : null;
      _settle(_shown ? 1 : 0);
      _directions();
    }
    if (ctl.full != _full) {
      _full = ctl.full;
      _directions(justLeft: !_full);
      unawaited(SystemChrome.setEnabledSystemUIMode(_full ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge));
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
    final free = ctl.set.rotate && ctl.shown && ctl.video != null;
    if (ctl.full && !_tall) {
      SystemChrome.setPreferredOrientations(_byTurning ? [...up, ...side] : side);
    } else if (free && !justLeft && !ctl.full) {
      SystemChrome.setPreferredOrientations([...up, ...side]);
    } else {
      SystemChrome.setPreferredOrientations(up);
      // Somebody who leaves the whole screen still holds the phone sideways for a moment.
      if (free && justLeft)
        _turnTimer = Timer(const Duration(milliseconds: 2500), () => mounted ? _directions() : null);
    }
  }

  void _toggleFull() {
    _byTurning = false;
    ctl.setFull(!ctl.full);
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
    if (typing || cmd) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.escape) {
      if (ctl.full) {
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
      app.lib.set((s) => s.level = l);
      unawaited(ctl.engine?.volume(l));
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
      LogicalKeyboardKey.keyI => () => ctl.show(!ctl.shown),
      LogicalKeyboardKey.keyC => ctl.toggleCaptions,
      LogicalKeyboardKey.keyN when shift => ctl.next,
      LogicalKeyboardKey.keyP when shift => ctl.previous,
      LogicalKeyboardKey.keyM => () {
        final off = ctl.set.level > 0;
        app.lib.set((s) => s.level = off ? 0 : 1);
        unawaited(ctl.engine?.volume(off ? 0 : 1));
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
    if (app.tab.value == i && i == 1 && !(nav?.canPop() ?? false)) _search.requestFocus();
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
        if (ctl.full) {
          _toggleFull();
        } else if (ctl.shown) {
          ctl.show(false);
        } else if (app.nav.currentState?.canPop() ?? false) {
          app.nav.currentState!.pop();
        } else if (app.tab.value != 0) {
          app.tab.value = 0;
        } else {
          SystemNavigator.pop();
        }
      },
      child: Focus(
        focusNode: _keys,
        autofocus: true,
        onKeyEvent: _key,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: LayoutBuilder(
            builder: (context, c) {
              _h = c.maxHeight;
              final wide = c.maxWidth >= YfSize.wide, pad = MediaQuery.viewPaddingOf(context);
              final pages = ValueListenableBuilder(
                valueListenable: app.tab,
                builder: (context, tab, _) => NavigatorPopHandler(
                  child: Navigator(
                    key: app.nav,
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
              return Stack(
                // Without it an empty child would shrink the whole app to nothing.
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    child: wide
                        ? Row(
                            children: [
                              ValueListenableBuilder(
                                valueListenable: app.tab,
                                builder: (_, tab, _) => _Side(tab: tab, onTab: _tab),
                              ),
                              Expanded(child: pages),
                            ],
                          )
                        : pages,
                  ),
                  if (!wide)
                    AnimatedBuilder(
                      animation: _open,
                      builder: (_, child) => Positioned(
                        left: 14,
                        right: 14,
                        bottom: barBottom - _open.value * 130,
                        child: ValueListenableBuilder(
                          valueListenable: app.tab,
                          builder: (_, tab, _) => _Bar(tab: tab, onTab: _tab),
                        ),
                      ),
                    ),
                  if (ctl.video != null) ..._player(context, c.biggest, wide, pad, barBottom),
                  if (!ctl.shown)
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: wide ? 26 : barBottom + 72 + (ctl.video != null ? 74 : 0),
                      child: Center(child: NoteBar(ctl.note)),
                    ),
                ],
              );
            },
          ),
          backgroundColor: p.bg,
        ),
      ),
    );
  }

  List<Widget> _player(BuildContext context, Size s, bool wide, EdgeInsets pad, double barBottom) {
    final p = context.yf, full = ctl.full;
    const side = 356.0;
    final left = wide ? YfSize.sidebar : 0.0, top = wide ? 14.0 : pad.top;
    final ar = ctl.size.isEmpty ? 16 / 9 : ctl.size.aspectRatio;
    // The room for the picture: an upright video gets more of it, but never the whole page.
    final roomW = wide ? s.width - left - side - 28 : s.width;
    final double roomH = (roomW / ar).clamp(
      min<double>(roomW * 9 / 21, s.height * 0.5),
      wide ? s.height * 0.68 : s.height * 0.56,
    );
    final big = full
        ? Offset.zero & s
        : Rect.fromLTWH(left + (wide ? 14 : 0), top, roomW, wide ? min<double>(roomH, roomW * 9 / 16) : roomH);
    final bar = wide
        ? Rect.fromLTWH(s.width - 360, s.height - 86, 340, 66)
        : Rect.fromLTWH(14, s.height - barBottom - 62 - 74, s.width - 28, 66);
    final small = Rect.fromLTWH(bar.left + 7, bar.top + 7, 92, 52);
    return [
      // The page behind and below the video.
      AnimatedBuilder(
        animation: _open,
        builder: (context, child) {
          final t = _open.value;
          if (t < 0.01 && !ctl.shown) return const SizedBox();
          return Positioned(
            left: left,
            right: 0,
            top: (1 - t) * s.height * 0.5,
            height: s.height,
            child: IgnorePointer(
              ignoring: t < 0.9,
              child: Opacity(opacity: Curves.easeOut.transform(((t - 0.25) / 0.75).clamp(0, 1)), child: child),
            ),
          );
        },
        child: ColoredBox(
          color: p.bg,
          child: Stack(
            children: [
              if (ctl.set.glow && !ctl.video!.mine)
                Positioned(top: 0, left: 0, right: 0, height: big.bottom + 140, child: _Glow(ctl.video!.thumb)),
              if (wide) ...[
                Positioned(left: 0, right: side + 14, top: big.bottom, bottom: 0, child: const WatchBody(only: true)),
                Positioned(right: 0, top: 0, bottom: 0, width: side, child: const WatchBody(only: false)),
              ] else
                Positioned.fill(top: big.bottom, child: const WatchBody()),
            ],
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
      AnimatedBuilder(
        animation: _open,
        builder: (context, child) {
          final t = full ? 1.0 : _open.value;
          final r = Rect.lerp(small, big, t)!;
          return Positioned.fromRect(
            rect: t < 0.02 ? r.shift(Offset(_away, 0)) : r,
            child: IgnorePointer(
              ignoring: t < 0.5,
              child: Opacity(
                opacity: t < 0.02 ? (1 - _away.abs() / s.width).clamp(0, 1) : 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(full ? 0 : lerpDouble(14, wide ? YfRadii.card : 0, t)!),
                  child: child,
                ),
              ),
            ),
          );
        },
        child: Stage(
          key: _stage,
          video: KeyedSubtree(key: _pic, child: ctl.engine?.view() ?? const SizedBox()),
          mini: !ctl.shown && !_dragging,
          wide: wide,
          onDrag: _drag,
          onDragEnd: _dragEnd,
          onFull: _toggleFull,
          onSmall: () => ctl.show(false),
        ),
      ),
    ];
  }
}

class _Glow extends StatelessWidget {
  const _Glow(this.url);
  final String url;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ClipRect(
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.55, 1],
          colors: [Colors.white, Color(0x00FFFFFF)],
        ).createShader(r),
        child: Opacity(
          opacity: context.yf.isDark ? 0.42 : 0.3,
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 42, sigmaY: 42, tileMode: TileMode.clamp),
            child: Pic(url, empty: const SizedBox()),
          ),
        ),
      ),
    ),
  );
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
          boxShadow: const [BoxShadow(color: Color(0x33320519), blurRadius: 26, offset: Offset(0, 8))],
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
                          ListenableBuilder(
                            listenable: ctl.engine?.at ?? ctl,
                            builder: (_, _) => Text(
                              ctl.failure?.say ?? (v.live ? 'Live' : '${clock(ctl.at)} of ${clock(ctl.length)}'),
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
      height: 62,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [BoxShadow(color: Color(0x29320519), blurRadius: 26, offset: Offset(0, 8))],
      ),
      child: Row(
        children: [
          for (final (i, it) in _ShellState._items.indexed)
            Expanded(
              child: YfPress(
                onTap: () => onTab(i),
                radius: 18,
                selected: tab == i,
                color: tab == i ? p.accentSoft : null,
                child: Stack(
                  children: [
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 2,
                        children: [
                          Icon(
                            tab == i ? _ShellState._filled[i] : it.icon,
                            size: 21,
                            color: tab == i ? p.accentText : p.inkSoft,
                          ),
                          Text(
                            it.label,
                            maxLines: 1,
                            style: YfType.small.weight(600).copyWith(color: tab == i ? p.accentText : p.inkSoft),
                          ),
                        ],
                      ),
                    ),
                    if (i == 2)
                      ListenableBuilder(
                        listenable: app.lib,
                        builder: (_, _) => app.lib.open.isEmpty
                            ? const SizedBox()
                            : Align(
                                alignment: const Alignment(0.55, -0.85),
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
