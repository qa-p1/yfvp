import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:window_manager/window_manager.dart';

import '../core/json.dart';
import '../core/store.dart';
import 'device.dart';

/// The window of a computer: it comes back where it was, fills the whole screen, and becomes a small one that stays above the others.
class Desk extends Device {
  Desk(this.store);
  final Store store;

  static bool get here => Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  static const _least = Size(380, 560), _leastSmall = Size(200, 112);

  /// Saves what is not saved yet. The window is gone then already.
  Future<void> Function()? beforeEnd;

  Window? _w;
  Rect? _large, _beforeFull, _tiny;
  bool _wasLargest = false, _placed = false, _moving = false;
  Timer? _keep;
  bool _wantFull = false;
  Completer<void>? _turned;
  Future<void>? _turning;

  void start() {
    final w = _w = WindowManager.instance.getCurrent() ?? WindowManager.instance.getAll().firstOrNull;
    if (w == null) return;
    final m = asMap(store.read('window'));
    _large = _rect(m?['large']);
    _tiny = _rect(m?['small']);
    _wasLargest = m?['largest'] == true;
    w.addListener(_heard);
    unawaited(_place());
    if (Platform.isMacOS) unawaited(_files());
    if (!Platform.isWindows) {
      for (final s in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
        s.watch().listen((_) => unawaited(end()));
      }
    }
  }

  /// Files that the Finder opens with yfvp, and addresses.
  Future<void> _files() async {
    const c = MethodChannel('yfvp/mac');
    void open(Object? l) {
      if (l is List) {
        for (final x in l.whereType<String>()) {
          onOpen?.call(x, null);
        }
      }
    }

    c.setMethodCallHandler((c) async => open(c.arguments));
    open(await c.invokeMethod<Object>('ready').catchError((_) => null));
  }

  /// Its frame is known, and a place can be given, only once it is on the screen.
  Future<void> _place() async {
    final w = _w!;
    for (var i = 0; i < 60 && !w.isVisible; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (Platform.isLinux) await _framed(w);
    w.minimumSize = _least.toNative();
    final room = _room(_large?.center);
    Rect? r;
    if (_large case final l? when _seen(l)) {
      r = l;
    } else if (room != null) {
      final s = Size(min(1320, room.width * 0.9), min(860, room.height * 0.9));
      r = Rect.fromCenter(center: room.center, width: s.width, height: s.height);
    }
    // Known from the start: the way back from the small window needs it, also when nobody ever moved this one.
    if (r != null) await _put(w, _large = r, () => !w.isFullScreen && !_moving);
    if (_wasLargest) w.maximize();
    // What the system does to a new window is not somebody moving it.
    Timer(const Duration(milliseconds: 800), () => _placed = true);
  }

  /// On Linux the window manager builds the frame after the window is there. Until then the frame measures one dot, and a size or
  /// a least size that is set comes out larger than the screen, or without the title bar.
  static Future<void> _framed(Window w) async {
    Rect? last;
    for (var i = 0, same = 0; i < 30 && same < 3; i++) {
      final frame = w.bounds.toRect(), inside = w.contentBounds.toRect();
      final real = frame.width >= inside.width && frame.height >= inside.height;
      same = real && frame == last ? same + 1 : 0;
      last = frame;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Gives the window its place, and on Linux looks whether it got it: a change of the frame may come later than our size. Ends
  /// after a second, for a window manager that wants it another way, and as soon as it is not [still] wanted.
  static Future<void> _put(Window w, Rect r, bool Function() still) async {
    w.bounds = r.toNative();
    if (!Platform.isLinux) return;
    for (var i = 0, right = 0; i < 10 && right < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!still()) return;
      final b = w.bounds.toRect();
      if ((b.width - r.width).abs() <= 1 && (b.height - r.height).abs() <= 1) {
        right++;
      } else {
        right = 0;
        w.bounds = r.toNative();
      }
    }
  }

  static Rect _area(native.Display d) => d.workArea.toRect();

  /// The part of the screen under [at] that windows may use.
  Rect? _room(Offset? at) {
    final all = native.DisplayManager.instance;
    if (at != null) {
      for (final d in all.getAll()) {
        if (_area(d).contains(at)) return _area(d);
      }
    }
    final d = all.getPrimary() ?? all.getAll().firstOrNull;
    return d == null ? null : _area(d);
  }

  /// A screen can be gone since the last time.
  bool _seen(Rect r) => native.DisplayManager.instance.getAll().any((d) {
    final i = _area(d).intersect(r);
    return i.width > 120 && i.height > 60;
  });

  static Rect? _rect(Object? o) => switch (o) {
    [final num x, final num y, final num w, final num h] when w > 100 && h > 60 => Rect.fromLTWH(
      x.toDouble(),
      y.toDouble(),
      w.toDouble(),
      h.toDouble(),
    ),
    _ => null,
  };

  void _heard(WindowEvent e) {
    switch (e) {
      case WindowCloseRequestedEvent():
        e.request.cancel();
        unawaited(end());
      case WindowMovedEvent() || WindowResizedEvent() || WindowMaximizedEvent() || WindowRestoredEvent():
        _keep?.cancel();
        _keep = Timer(const Duration(milliseconds: 500), _remember);
      case WindowEnteredFullScreenEvent():
        _beforeFull ??= _large; // it began with the system's own button
        _turned?.complete();
        _turned = null;
      case WindowExitedFullScreenEvent():
        _afterFull();
        if (_turning == null || !_wantFull) onFullEnded?.call();
        _turned?.complete();
        _turned = null;
      default:
    }
  }

  /// A Mac may give the window the size it was made with, not the one it had before the whole screen.
  void _afterFull() {
    final w = _w, r = _beforeFull;
    _beforeFull = null;
    if (!Platform.isMacOS || w == null || r == null || small.value || _moving || _wasLargest || !_seen(r)) return;
    w.bounds = (_large = r).toNative();
  }

  void _remember() {
    final w = _w;
    // On the way back from the whole screen it has no size of its own yet.
    if (Platform.isMacOS && _beforeFull != null) return;
    if (w == null || !_placed || _moving || w.isFullScreen || w.isMinimized || !w.isVisible) return;
    if (small.value) {
      _tiny = w.bounds.toRect();
    } else {
      _wasLargest = w.isMaximized;
      if (!_wasLargest) _large = w.bounds.toRect();
    }
    List<int>? l(Rect? r) => r == null ? null : [r.left.round(), r.top.round(), r.width.round(), r.height.round()];
    store.write('window', () => {'large': ?l(_large), 'small': ?l(_tiny), 'largest': _wasLargest});
  }

  /// To the front, because yfvp was opened a second time.
  void show() {
    final w = _w;
    if (w == null) return;
    if (w.isMinimized) w.restore();
    w
      ..show()
      ..focus();
  }

  /// Moves the window with the pointer, for the small one that has no title bar.
  void drag() => _w?.startDragging();

  Future<void> end() async {
    _remember();
    _w?.hide();
    try {
      await beforeEnd?.call().timeout(const Duration(seconds: 4));
    } on Object {
      // Leaving matters more than the last second.
    }
    exit(0);
  }

  @override
  Future<void> setFull(bool on) async {
    final w = _w;
    if (w == null || (_turning == null ? w.isFullScreen : _wantFull) == on || small.value) return;
    // Not while a Mac is still on its way back from the last time.
    if (on && !(Platform.isMacOS && _beforeFull != null)) {
      _before(w);
      _beforeFull = _large;
    }
    await _turn(w, on);
  }

  /// Into the whole screen or out of it. A Mac takes a second or more for it and does not listen meanwhile, so it is asked again
  /// when it is done, until it is what was wanted last.
  Future<void> _turn(Window w, bool on) async {
    _wantFull = on;
    if (!Platform.isMacOS) {
      w.isFullScreen = on;
      return;
    }
    Future<void> ask() async {
      for (var i = 0; i < 8 && w.isFullScreen != _wantFull; i++) {
        final turned = _turned = Completer<void>();
        w.isFullScreen = _wantFull;
        await turned.future.timeout(const Duration(seconds: 2), onTimeout: () {});
      }
    }

    await (_turning ??= ask().whenComplete(() => _turning = _turned = null));
  }

  /// Keeps the size that the window comes back to.
  void _before(Window w) {
    _wasLargest = w.isMaximized;
    if (!_wasLargest) _large = w.bounds.toRect();
  }

  @override
  Future<bool> canSmall() async => _w != null;

  @override
  Future<void> setSmall(bool on, Size video) async {
    final w = _w;
    if (w == null || on == small.value || _moving) return;
    _moving = true;
    try {
      if (on) {
        if (w.isFullScreen || _turning != null && _wantFull) {
          final before = _beforeFull;
          await _turn(w, false);
          for (var i = 0; i < 120 && w.isFullScreen; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          if (Platform.isMacOS && w.isFullScreen) return; // a small window cannot be made of it
          await Future<void>.delayed(Duration(milliseconds: Platform.isMacOS ? 700 : 150));
          // Not what it measured on the way.
          _large = before ?? _large;
        } else if (_beforeFull case final r? when Platform.isMacOS) {
          _large = r; // it is still on its way back from the whole screen
        } else {
          _before(w);
        }
        if (w.isMaximized) w.unmaximize();
        small.value = true;
        final shape = video.isEmpty ? 16 / 9 : video.aspectRatio;
        final r = _smallPlace(shape);
        w
          ..minimumSize = _leastSmall.toNative()
          ..titleBarStyle = TitleBarStyle.hidden
          ..isWindowControlButtonsVisible = false
          ..isAlwaysOnTop = true
          ..isVisibleOnAllWorkspaces = true;
        await _put(w, r, () => !w.isFullScreen);
        await Future<void>.delayed(const Duration(milliseconds: 120));
        w.aspectRatio = shape;
      } else {
        w
          ..aspectRatio = 0
          ..isVisibleOnAllWorkspaces = false
          ..isAlwaysOnTop = false
          ..titleBarStyle = TitleBarStyle.normal
          ..isWindowControlButtonsVisible = true
          ..minimumSize = _least.toNative();
        if (_large case final r?) await _put(w, r, () => !w.isFullScreen);
        if (_wasLargest) w.maximize();
        small.value = false;
        w.focus();
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
    } finally {
      _moving = false;
    }
  }

  /// Where it stood the last time, in the shape of this video, else in the lower right corner.
  Rect _smallPlace(double shape) {
    final area = switch (_tiny) {
      final r? => r.width * r.height,
      _ => 420.0 * 236,
    };
    final h = sqrt(area / shape), size = Size(h * shape, h);
    if (_tiny case final r? when _seen(r)) return Rect.fromLTWH(r.left, r.top, size.width, size.height);
    final room = _room(_large?.center) ?? const Rect.fromLTWH(0, 0, 1280, 720);
    return Rect.fromLTWH(room.right - size.width - 24, room.bottom - size.height - 24, size.width, size.height);
  }

  /// Another video, with another shape.
  void reshape(Size video) {
    final w = _w;
    if (w == null || !small.value || _moving || video.isEmpty) return;
    final b = w.bounds.toRect(), shape = video.aspectRatio;
    if ((b.width / b.height - shape).abs() < 0.02) return;
    final h = sqrt(b.width * b.height / shape);
    w
      ..aspectRatio = 0
      ..bounds = Rect.fromLTWH(b.left, b.top, h * shape, h).toNative()
      ..aspectRatio = shape;
  }

  /// Another size [times] times while everything goes on, then back the way yfvp always does it. For the test.
  Future<void> shake(int times) async {
    final w = _w;
    if (w == null) return;
    final r = w.bounds.toRect();
    for (var i = 0; i < times; i++) {
      w.bounds = (i.isEven ? Rect.fromLTWH(r.left, r.top, r.width + 60, r.height + 30) : r).toNative();
      await Future<void>.delayed(Duration(milliseconds: i % 8 == 7 ? 400 : 60));
    }
    await _put(w, r, () => true);
  }

  /// What the window is now, for the test on every system.
  Map<String, Object?> get state {
    final w = _w;
    if (w == null) return const {};
    final b = w.bounds;
    return {'x': b.x, 'y': b.y, 'width': b.width, 'height': b.height, 'full': w.isFullScreen, 'top': w.isAlwaysOnTop};
  }
}
