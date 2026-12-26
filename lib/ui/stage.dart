import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../player/ctl.dart';
import '../youtube/captions.dart';
import '../youtube/extras.dart';
import '../youtube/models.dart';
import 'app.dart';
import 'bits.dart';
import 'brand.dart';
import 'glow.dart';
import 'sheets.dart';

/// What a finger is doing on the video.
enum _Doing { nothing, waiting, holding, seeking, light, sound, dragging, pinching }

/// The picture with everything on it: gestures, buttons, timeline, captions. It fills the box it is given.
class Stage extends StatefulWidget {
  const Stage({
    super.key,
    required this.video,
    this.mini = false,
    this.wide = false,
    this.onDrag,
    this.onDragEnd,
    this.onLift,
    this.onLiftEnd,
    this.onFull,
    this.onSmall,
  });

  /// The picture itself. It lives outside, so it never blinks when this is built again.
  final Widget video;
  final bool mini;

  /// Beside other things on a computer.
  final bool wide;

  /// The finger pulls the video down to make it small. The page around moves with it.
  final ValueChanged<double>? onDrag;
  final ValueChanged<double>? onDragEnd;

  /// The finger pulls the video up to the whole screen, or down from there. It grows and shrinks with the finger.
  final ValueChanged<double>? onLift;
  final void Function(double way, double speed)? onLiftEnd;
  final VoidCallback? onFull;
  final VoidCallback? onSmall;

  @override
  State<Stage> createState() => _StageState();
}

class _StageState extends State<Stage> with TickerProviderStateMixin {
  Ctl get ctl => context.app.ctl;

  bool _controls = true;
  Timer? _hide, _holdTimer, _tapTimer;

  // Fingers
  final _fingers = <int, Offset>{};
  Offset _start = Offset.zero;
  _Doing _doing = _Doing.nothing;
  double _base = 0;
  DateTime _lastTap = DateTime(2000);
  int _side = 0;
  DateTime _lastTwo = DateTime(2000);
  bool _two = false;
  VelocityTracker? _speed;

  // What is shown while it happens
  double? _to;

  /// The finger is on the timeline, so the small picture stands over it there.
  bool _onBar = false;
  double? _level;
  int _jumped = 0;
  int _jumpSide = 0;
  Timer? _jumpTimer;
  bool _lockHint = false;

  // Zoom: 1 is the whole picture, more is closer
  double _zoom = 1, _zoom0 = 1, _spread0 = 1;
  Offset _pan = Offset.zero, _pan0 = Offset.zero, _mid0 = Offset.zero;

  @override
  void initState() {
    super.initState();
    _later();
  }

  @override
  void dispose() {
    for (final t in [_hide, _holdTimer, _tapTimer, _jumpTimer]) {
      t?.cancel();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(Stage old) {
    super.didUpdateWidget(old);
    if (old.mini && !widget.mini) _show();
    if (widget.mini && _zoom != 1) _reset();
  }

  void _reset() {
    _zoom = 1;
    _pan = Offset.zero;
  }

  void _show([bool on = true]) {
    setState(() => _controls = on);
    if (on) _later();
  }

  void _later() {
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 3000), () {
      if (!mounted || !_controls) return;
      // Not under a finger that is busy. A moment later then.
      if (_doing != _Doing.nothing || _to != null || _fingers.isNotEmpty) return _later();
      setState(() => _controls = false);
    });
  }

  Size get _box => (context.findRenderObject()! as RenderBox).size;

  /// How close it has to be so that no black edge is left.
  double _fillZoom() {
    final s = ctl.size, b = _box;
    if (s.isEmpty || b.isEmpty) return 1;
    final fit = min(b.width / s.width, b.height / s.height), cover = max(b.width / s.width, b.height / s.height);
    return cover / fit;
  }

  /// The shape of the video. Until it is known, the usual one.
  double get _shape => ctl.size.isEmpty ? 16 / 9 : ctl.size.aspectRatio;

  /// Room that the video leaves free on the whole screen. The colours of the video float there.
  bool _glows(BoxConstraints c) {
    if (!ctl.full || widget.mini || !ctl.set.glow || ctl.listening || (ctl.video?.mine ?? true) || c.biggest.isEmpty) {
      return false;
    }
    return (c.maxWidth / c.maxHeight / _shape - 1).abs() > 0.02;
  }

  // Fingers

  /// Set by what lies under the finger, before [_down] hears of it: the bare picture, or the timeline.
  bool _bare = false, _onLine = false;

  /// The finger began on the bare picture, so a tap is for the picture and not for a button.
  bool _onPicture = false;

  /// This finger did more than tap. The button under it must not think it was pressed.
  bool _spent = false;

  void _down(PointerDownEvent e) {
    final bare = _bare, line = _onLine;
    _bare = _onLine = false;
    if (widget.mini || line) return;
    if (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryButton) return;
    _fingers[e.pointer] = e.localPosition;
    if (_fingers.length == 1) {
      _onPicture = bare;
      _spent = false;
      _start = e.localPosition;
      _two = false;
      _speed = VelocityTracker.withKind(e.kind)..addPosition(e.timeStamp, e.localPosition);
      _doing = _Doing.waiting;
      if (ctl.locked) return;
      if (ctl.set.gestures && e.kind != PointerDeviceKind.mouse) {
        _holdTimer?.cancel();
        _holdTimer = Timer(const Duration(milliseconds: 420), () {
          if (_doing != _Doing.waiting || _fingers.length != 1 || ctl.held) return;
          _doing = _Doing.holding;
          _spent = true;
          HapticFeedback.mediumImpact();
          ctl.hold(ctl.set.holdSpeed);
          setState(() {
            _controls = false;
            _lockHint = true;
          });
        });
      }
    } else if (_fingers.length == 2 && !ctl.locked) {
      _holdTimer?.cancel();
      if (_doing == _Doing.holding) return;
      _two = true;
      _spent = true;
      _doing = _Doing.pinching;
      final f = _fingers.values.toList();
      _spread0 = max(20, (f[0] - f[1]).distance);
      _mid0 = (f[0] + f[1]) / 2;
      _zoom0 = _zoom;
      _pan0 = _pan;
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_fingers.containsKey(e.pointer)) return;
    _fingers[e.pointer] = e.localPosition;
    _speed?.addPosition(e.timeStamp, e.localPosition);
    final d = e.localPosition - _start, b = _box;
    switch (_doing) {
      case _Doing.waiting:
        if (d.distance < 14) return;
        _holdTimer?.cancel();
        _spent = true;
        if (ctl.locked) return;
        if (d.dx.abs() > d.dy.abs()) {
          if (!ctl.set.slideSeek || !ctl.set.gestures || (ctl.video?.live ?? true) || ctl.length < 5) {
            _doing = _Doing.nothing;
            return;
          }
          _doing = _Doing.seeking;
          _start = e.localPosition;
          _base = ctl.at;
          setState(() => _to = _base);
        } else if (ctl.held && d.dy > 0) {
          // The speed was locked with a swipe up, and a swipe down lets it go again.
          _doing = _Doing.nothing;
          HapticFeedback.lightImpact();
          ctl.release(unlock: true);
        } else if (ctl.full && ctl.set.gestures && _start.dx < b.width * 0.35) {
          _doing = _Doing.light;
          _grab(ctl.engine?.brightness());
        } else if (ctl.full && ctl.set.gestures && _start.dx > b.width * 0.65) {
          _doing = _Doing.sound;
          _grab(ctl.engine?.loudness());
        } else {
          _doing = _Doing.dragging;
        }
      case _Doing.holding:
        if (d.dy < -46 && !ctl.held) {
          HapticFeedback.heavyImpact();
          ctl.keepHold();
          setState(() => _lockHint = false);
        } else if (d.dy > 46 && ctl.held) {
          HapticFeedback.lightImpact();
          _doing = _Doing.nothing;
          ctl.release(unlock: true);
        } else if (!ctl.held && d.dx.abs() > 34) {
          // Sideways: a little faster or slower than the usual.
          final s = ((ctl.set.holdSpeed + (d.dx / 60).truncate() * 0.25) * 4).round() / 4;
          if (s != ctl.holding && s >= 0.5 && s <= ctl.fastest) {
            HapticFeedback.selectionClick();
            ctl.hold(s);
          }
        }
      case _Doing.seeking:
        final span = min(ctl.length, max(90.0, ctl.length * 0.12));
        // The further the finger is from where it began, up or down, the finer it gets.
        final fine = 1 / (1 + max(0, (e.localPosition.dy - _start.dy).abs() - 40) / 60);
        _base += e.delta.dx / b.width * span * fine;
        _base = _base.clamp(0, ctl.length);
        _chapterTick(_to, _base);
        setState(() => _to = _base);
      case _Doing.light:
      case _Doing.sound:
        final l = _level;
        if (l == null) return;
        final n = (l - e.delta.dy / (b.height * 0.7)).clamp(0.0, 1.0);
        setState(() => _level = n);
        unawaited(_doing == _Doing.light ? ctl.engine?.brightness(n) : ctl.engine?.loudness(n));
      case _Doing.dragging:
        if (_zoom > 1.01) {
          setState(() => _pan = _held(_pan + e.delta));
        } else if (ctl.full || d.dy < 0) {
          widget.onDrag?.call(0);
          widget.onLift?.call(ctl.full ? max(0, d.dy) : d.dy);
        } else {
          widget.onLift?.call(0);
          widget.onDrag?.call(d.dy);
        }
      case _Doing.pinching:
        if (_fingers.length < 2) return;
        final f = _fingers.values.toList();
        final s = (f[0] - f[1]).distance / _spread0, mid = (f[0] + f[1]) / 2;
        if ((s - 1).abs() < 0.04 && (mid - _mid0).distance < 10 && _zoom == _zoom0) return;
        _two = false;
        setState(() {
          _zoom = (_zoom0 * s).clamp(0.85, 8);
          _pan = _held(_pan0 + (mid - _mid0));
        });
      case _Doing.nothing:
        break;
    }
  }

  /// A small tick where a chapter begins.
  void _chapterTick(double? from, double? to) {
    if (from == null || to == null) return;
    int of(double t) => ctl.chapters.lastIndexWhere((c) => c.start <= t + 0.05);
    if (of(from) != of(to)) HapticFeedback.selectionClick();
  }

  void _grab(Future<double?>? f) {
    _level = null;
    f?.then((v) {
      if (mounted && (_doing == _Doing.light || _doing == _Doing.sound)) setState(() => _level = v);
    });
  }

  /// The picture can't be pushed out of its box.
  Offset _held(Offset o) {
    final b = _box, s = ctl.size;
    final fit = s.isEmpty ? 1.0 : min(b.width / s.width, b.height / s.height);
    final w = max(0.0, (s.isEmpty ? b.width : s.width * fit) * _zoom - b.width) / 2;
    final h = max(0.0, (s.isEmpty ? b.height : s.height * fit) * _zoom - b.height) / 2;
    return Offset(o.dx.clamp(-w, w), o.dy.clamp(-h, h));
  }

  void _up(PointerEvent e, {bool cancelled = false}) {
    if (_fingers.remove(e.pointer) == null) return;
    if (_doing == _Doing.pinching) {
      if (_fingers.isNotEmpty) return;
      _pinched();
      _doing = _Doing.nothing;
      return;
    }
    if (_fingers.isNotEmpty) return;
    _holdTimer?.cancel();
    final was = _doing, d = e.localPosition - _start;
    _doing = _Doing.nothing;
    switch (was) {
      case _Doing.waiting:
        if (!cancelled && _onPicture) _tapped(e);
      case _Doing.holding:
        ctl.release();
        setState(() => _lockHint = false);
        if (ctl.held) ctl.say('${_x(ctl.now)} stays on. Swipe down to end it.');
      case _Doing.seeking:
        final to = _to;
        setState(() => _to = null);
        if (to != null && !cancelled) ctl.seek(to);
      case _Doing.light:
      case _Doing.sound:
        setState(() => _level = null);
      case _Doing.dragging:
        if (_zoom > 1.01) break;
        final v = _speed?.getVelocity().pixelsPerSecond.dy ?? 0;
        if (ctl.full && !cancelled && d.dy < 0) {
          // Up on the whole screen: what stands beside the video.
          widget.onLiftEnd?.call(0, 0);
          if (d.dy < -46 || v < -600) ctl.lookAt(_lastBeside());
        } else if (ctl.full || d.dy < 0) {
          if (!ctl.full) widget.onDragEnd?.call(-1);
          widget.onLiftEnd?.call(cancelled ? 0 : d.dy, cancelled ? 0 : v);
        } else {
          widget.onDragEnd?.call(v);
        }
      case _Doing.pinching:
      case _Doing.nothing:
        break;
    }
    _later();
  }

  void _pinched() {
    if (_two) {
      // Two fingers, tapped twice: the next chapter. On the left half the one before.
      final now = DateTime.now();
      if (now.difference(_lastTwo).inMilliseconds < 450) {
        if (!ctl.toChapter(_mid0.dx < _box.width / 2 ? -1 : 1)) ctl.say('This video has no chapters.');
        _lastTwo = DateTime(2000);
      } else {
        _lastTwo = now;
      }
      return;
    }
    final fill = _fillZoom();
    setState(() {
      if (_zoom < 1.04 || (_zoom < _zoom0 && _zoom < fill)) {
        _reset();
      } else if (fill > 1.02 && _zoom < fill * 1.18) {
        _zoom = fill;
        _pan = Offset.zero;
      }
      _pan = _held(_pan);
    });
    HapticFeedback.selectionClick();
    if (_zoom == 1 && _zoom0 != 1) ctl.say('The whole picture.');
    if (_zoom == fill && fill > 1.02 && _zoom0 != fill) ctl.say('Fills the screen.');
  }

  void _tapped(PointerEvent e) {
    if (ctl.locked) {
      _show();
      return;
    }
    if (e.kind == PointerDeviceKind.mouse) {
      final now = DateTime.now();
      if (now.difference(_lastTap).inMilliseconds < 300) {
        _tapTimer?.cancel();
        widget.onFull?.call();
      } else {
        _tapTimer = Timer(const Duration(milliseconds: 220), ctl.toggle);
      }
      _lastTap = now;
      return;
    }
    final now = DateTime.now(), x = e.localPosition.dx / _box.width;
    final side = x < 0.36 ? -1 : (x > 0.64 ? 1 : 0);
    final quick = now.difference(_lastTap).inMilliseconds < (_jumped > 0 ? 700 : 290);
    _lastTap = now;
    if (quick && side != 0 && side == _side && ctl.set.gestures && !(ctl.video?.live ?? true)) {
      _tapTimer?.cancel();
      HapticFeedback.selectionClick();
      // Every further tap adds ten more seconds.
      setState(() {
        _jumped = _jumpSide == side ? _jumped + ctl.set.jump : ctl.set.jump;
        _jumpSide = side;
      });
      ctl.jump(side * ctl.set.jump.toDouble());
      _jumpTimer?.cancel();
      _jumpTimer = Timer(const Duration(milliseconds: 750), () {
        if (mounted) setState(() => _jumped = 0);
      });
      return;
    }
    if (quick && side == 0 && _side == 0 && _zoom != 1) {
      _tapTimer?.cancel();
      setState(_reset);
      return;
    }
    _side = side;
    final on = !_controls;
    _tapTimer?.cancel();
    // Showing is instant. Hiding waits a moment, in case this is the first half of a double tap.
    if (on) {
      _tapTimer = Timer(const Duration(milliseconds: 160), () => mounted ? _show() : null);
    } else {
      _tapTimer = Timer(const Duration(milliseconds: 200), () => mounted ? _show(false) : null);
    }
  }

  Beside _lastBeside() => ctl.video?.mine ?? false
      ? (ctl.lines.isEmpty ? Beside.next : Beside.words)
      : ctl.beside ?? (ctl.chapters.isEmpty ? Beside.next : Beside.parts);

  static String _x(double s) => '${s.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}×';

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return ListenableBuilder(
      listenable: Listenable.merge([ctl, app.lib]),
      builder: (context, _) {
        final v = ctl.video;
        if (v == null) return const SizedBox();
        final e = ctl.engine;
        // Over a video that is over they stay, because what to do next is the question then.
        final over = ctl.over;
        final on =
            (_controls || over) && !widget.mini && _doing != _Doing.holding && _doing != _Doing.dragging && !ctl.locked;
        return MouseRegion(
          cursor: ctl.full && !on ? SystemMouseCursors.none : MouseCursor.defer,
          onHover: (_) {
            if (!_controls) {
              _show();
            } else {
              _later();
            }
          },
          // Around everything, so that a finger may begin on a button and still hold, swipe or pinch.
          child: Listener(
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: (e) => _up(e, cancelled: true),
            onPointerSignal: (s) {
              if (s is PointerScrollEvent && ctl.full) _wheel(s.scrollDelta.dy);
            },
            child: ClipRect(
              child: ColoredBox(
                color: Colors.black,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LayoutBuilder(
                      builder: (context, c) => AnimatedSwitcher(
                        duration: context.yfCalm ? Duration.zero : YfMotion.standard,
                        layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, ?now]),
                        child: _glows(c) ? const Glow(whole: true) : const SizedBox.expand(),
                      ),
                    ),
                    if (e != null)
                      Transform.translate(
                        offset: _pan,
                        child: Transform.scale(
                          scale: _zoom,
                          // Only as large as the video itself, because a player paints black around it.
                          child: Center(
                            child: AspectRatio(aspectRatio: _shape, child: widget.video),
                          ),
                        ),
                      ),
                    // Over the player, which is black until its first picture has come.
                    if (!v.mine && !ctl.listening && ctl.tries == 0 && (ctl.loading || ctl.size.isEmpty))
                      Pic(v.thumbBig, other: v.thumb, fit: BoxFit.contain, empty: const SizedBox()),
                    if (ctl.listening && !widget.mini) Listening(playing: ctl.playing),
                    if (!widget.mini) Listener(behavior: HitTestBehavior.opaque, onPointerDown: (_) => _bare = true),
                    if (!widget.mini) ...[
                      IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: on ? 1 : 0,
                          duration: context.yfCalm ? Duration.zero : YfMotion.quick,
                          child: const _Shade(),
                        ),
                      ),
                      // Over the shade, so that they stay as bright as they were, and under the buttons.
                      if (ctl.captionsOn && ctl.lines.isNotEmpty)
                        AnimatedOpacity(
                          // On the small picture there is no room for both, and the words stand below it.
                          opacity: on && !ctl.full || _to != null ? 0 : 1,
                          duration: context.yfCalm ? Duration.zero : YfMotion.quick,
                          child: _Captions(raised: on),
                        ),
                      _Fading(
                        on: on,
                        // On its way from small to large there is no room for buttons yet.
                        child: LayoutBuilder(
                          builder: (_, c) => c.maxWidth < 260 || c.maxHeight < 150
                              ? const SizedBox()
                              : MediaQuery.withClampedTextScaling(
                                  // Over a picture there is only so much room.
                                  maxScaleFactor: 1.3,
                                  child: _Controls(
                                    wide: widget.wide || ctl.full,
                                    onSmall: widget.onSmall,
                                    onFull: widget.onFull,
                                    touched: () {
                                      _later();
                                      return !_spent;
                                    },
                                    onLine: () => _onLine = true,
                                    // While it still grows there is no room for the edges of the screen.
                                    low: c.maxHeight < 300,
                                    narrow: c.maxWidth < 310,
                                    pulling: _to != null,
                                    beside: _lastBeside,
                                    preview: (t) {
                                      if (t != null) _chapterTick(_to, t);
                                      setState(() {
                                        _to = t;
                                        _onBar = t != null;
                                      });
                                      _later();
                                    },
                                  ),
                                ),
                        ),
                      ),
                      if (!on && !ctl.full) const Align(alignment: Alignment.bottomCenter, child: _ThinLine()),
                      if (_jumped > 0) _Jump(side: _jumpSide, seconds: _jumped),
                      if (ctl.holding != null) _HoldNote(speed: _x(ctl.holding!), locked: ctl.held, hint: _lockHint),
                      if (_to != null) _Preview(at: _to!, from: ctl.at, onBar: _onBar),
                      if (_level != null) _Level(value: _level!, sun: _doing == _Doing.light),
                      if (ctl.locked) _Locked(shown: _controls),
                      if (_to == null) _Corner(low: !on),
                    ],
                    if (ctl.loading && !widget.mini || (e?.waiting.value ?? false) && ctl.playing)
                      const IgnorePointer(child: Center(child: _Spinner())),
                    if (ctl.failure != null && !widget.mini) _Broken(ctl.failure!, onSmall: widget.onSmall),
                    if (!ctl.tiny && (ctl.engine?.small.value ?? false))
                      const _Elsewhere(Ph.pictureInPicture, 'It plays in the small window.'),
                    if (ctl.engine?.onTv.value ?? false) const _Elsewhere(Ph.television, 'It plays on the TV.'),
                    if (!widget.mini)
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: on ? _underRoom(context) - 12 : 18,
                        child: Center(child: NoteBar(app.ctl.note, onPicture: true)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _wheel(double dy) {
    final l = (ctl.set.level - dy.sign * 0.05).clamp(0.0, ctl.engine?.loudest ?? 1.0);
    ctl.setLevel(l);
    ctl.say('Sound ${(l * 100).round()}%');
  }
}

/// Comes and goes softly. Once it is gone it is really gone, and nothing in it is counted or drawn any more.
class _Fading extends StatefulWidget {
  const _Fading({required this.on, required this.child});
  final bool on;
  final Widget child;
  @override
  State<_Fading> createState() => _FadingState();
}

class _FadingState extends State<_Fading> {
  late bool _gone = !widget.on;

  @override
  void didUpdateWidget(_Fading old) {
    super.didUpdateWidget(old);
    if (widget.on) _gone = false;
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !widget.on,
    child: AnimatedOpacity(
      opacity: widget.on ? 1 : 0,
      duration: context.yfCalm ? Duration.zero : YfMotion.quick,
      onEnd: () => widget.on ? null : setState(() => _gone = true),
      child: _gone ? const SizedBox.expand() : widget.child,
    ),
  );
}

/// How much the buttons below take away from the picture.
double _underRoom(BuildContext context) =>
    context.app.ctl.full ? 98 + max(6, MediaQuery.paddingOf(context).bottom) : 88;

/// Comes only when it takes longer than a moment, so it does not flash after every jump.
class _Spinner extends StatefulWidget {
  const _Spinner();
  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner> {
  bool _on = false;
  late final Timer _t = Timer(const Duration(milliseconds: 380), () => setState(() => _on = true));

  @override
  void initState() {
    super.initState();
    _t;
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 74,
    child: _on
        ? const CircularProgressIndicator(strokeWidth: 4, color: Color(0xFFF2F4F6), strokeCap: StrokeCap.round)
        : null,
  );
}

class _Round extends StatelessWidget {
  const _Round(this.icon, this.label, this.onTap, {this.size = 52, this.icon2 = 26});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size;
  final double icon2;
  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.35 : 1,
    child: YfPress(
      onTap: onTap,
      label: label,
      radius: size / 2,
      color: const Color(0x9E0B0C0D),
      child: SizedBox.square(
        dimension: size,
        child: Icon(icon, size: icon2, color: Colors.white),
      ),
    ),
  );
}

/// Darker above and below, so that white buttons can be read on every picture.
class _Shade extends StatelessWidget {
  const _Shade();
  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0, 0.34, 0.52, 1],
        colors: [Color(0x99070809), Color(0x00070809), Color(0x00070809), Color(0xC7070809)],
      ),
    ),
    child: SizedBox.expand(),
  );
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.wide,
    required this.onSmall,
    required this.onFull,
    required this.touched,
    required this.onLine,
    required this.preview,
    required this.pulling,
    required this.beside,
    required this.low,
    required this.narrow,
  });
  final bool wide;

  /// A finger pulls the timeline. Only that matters then.
  final bool pulling;

  final bool low;

  /// Something stands beside the video on a small screen. What is seldom needed waits until it is gone.
  final bool narrow;

  /// What opens beside the video.
  final Beside Function() beside;
  final VoidCallback? onSmall, onFull;

  /// False when the finger held or swiped: then it was no press.
  final bool Function() touched;
  final VoidCallback onLine;
  final ValueChanged<double?> preview;

  @override
  Widget build(BuildContext context) {
    final app = context.app, ctl = app.ctl, v = ctl.video!;
    final live = v.live;
    Widget b(IconData i, String l, VoidCallback? f, {Color? c}) => YfIconButton(
      icon: i,
      label: l,
      iconColor: c ?? Colors.white,
      onTap: f == null
          ? null
          : () {
              if (touched()) f();
            },
    );
    final edge = ctl.full && !low ? MediaQuery.paddingOf(context) : EdgeInsets.zero;
    Widget quiet(Widget w) =>
        AnimatedOpacity(opacity: pulling ? 0 : 1, duration: context.yfCalm ? Duration.zero : YfMotion.quick, child: w);
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            edge.left,
            ctl.full ? max(4, edge.top) : 0,
            edge.right,
            ctl.full ? max(6, edge.bottom) : 0,
          ),
          child: Column(
            children: [
              quiet(
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Row(
                    children: [
                      b(
                        Ph.caretDown,
                        ctl.full ? 'Leave the whole screen' : 'Make it small',
                        ctl.full ? onFull : onSmall,
                      ),
                      Expanded(
                        child: wide
                            ? Text(
                                app.rules.title(v),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: YfType.strong.copyWith(color: Colors.white),
                              )
                            : const SizedBox(),
                      ),
                      if (!narrow)
                        b(Ph.pictureInPicture, 'Small window over other apps', () async {
                          if (!await (ctl.engine?.canSmall() ?? Future.value(false))) {
                            ctl.say('This device has no small window.');
                            return;
                          }
                          await ctl.engine?.setSmall(true);
                        }),
                      if (!narrow)
                        b(Ph.screencast, 'Send to a TV', () async {
                          if (!await (ctl.engine?.tv() ?? Future.value(false)))
                            ctl.say('No TV can be reached from here.');
                        }),
                      b(
                        ctl.captionsOn ? PhFill.closedCaptioning : Ph.closedCaptioning,
                        'Captions',
                        ctl.toggleCaptions,
                        c: ctl.captionsOn ? const Color(0xFFF2F4F6) : null,
                      ),
                      if (ctl.full) b(Ph.lockSimpleOpen, 'Lock the buttons', () => ctl.setLocked(true)),
                      b(Ph.gear, 'Speed, quality, timer', () => showPlayerSheet(context)),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
                child: Row(
                  children: [
                    if (live)
                      YfPress(
                        onTap: () => ctl.seek(ctl.length),
                        radius: 8,
                        child: Tag(ctl.length - ctl.at < 25 ? 'Live' : 'Go to live', icon: PhFill.broadcast),
                      )
                    else
                      Picked<String>(
                        of: ctl.engine?.at ?? ctl,
                        pick: () => ctl.set.timeLeft
                            ? '${clock(max(0, ctl.length - ctl.at))} left of ${clock(ctl.length)}'
                            : '${clock(ctl.at)} of ${clock(ctl.length)}',
                        builder: (_, time, _) => YfPress(
                          onTap: () {
                            if (touched()) ctl.lib.set((s) => s.timeLeft = !s.timeLeft);
                          },
                          radius: 10,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Center(
                              widthFactor: 1,
                              child: Text(time, style: YfType.numberSmall.weight(600).copyWith(color: Colors.white)),
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ctl.chapters.isEmpty || narrow
                          ? const SizedBox()
                          : Align(
                              alignment: Alignment.centerLeft,
                              child: YfPress(
                                onTap: () {
                                  if (!touched()) return;
                                  ctl.beside == Beside.parts ? ctl.closeBeside() : ctl.lookAt(Beside.parts);
                                },
                                radius: 10,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(minHeight: 44),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      spacing: 4,
                                      children: [
                                        Flexible(
                                          child: Picked<String>(
                                            of: ctl.engine?.at ?? ctl,
                                            pick: () => ctl.chapter?.title ?? 'Chapters',
                                            builder: (_, name, _) => Text(
                                              name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: YfType.caption.weight(600).copyWith(color: Colors.white),
                                            ),
                                          ),
                                        ),
                                        const Icon(Ph.caretRight, size: 14, color: Colors.white),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                    if (ctl.speed != 1 && !narrow)
                      YfPress(onTap: () => showPlayerSheet(context), radius: 8, child: Tag(_StageState._x(ctl.speed))),
                    if (ctl.full)
                      b(
                        Ph.sidebarSimple,
                        'Chapters, comments and more',
                        () => ctl.beside == null ? ctl.lookAt(beside()) : ctl.closeBeside(),
                      ),
                    b(
                      ctl.full ? Ph.arrowsIn : Ph.arrowsOut,
                      ctl.full ? 'Leave the whole screen' : 'Whole screen',
                      onFull,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
                child: Listener(
                  onPointerDown: (_) => onLine(),
                  child: Timeline(preview: preview),
                ),
              ),
            ],
          ),
        ),
        IgnorePointer(
          ignoring: pulling,
          child: quiet(
            Center(
              // On its way between small and large there is a moment with a hair too little room.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: ctl.full ? (MediaQuery.sizeOf(context).width < 480 ? 16 : 38) : 22,
                  children: [
                    if (ctl.full || wide)
                      // After five seconds it leads to the beginning, also when there is none before.
                      Picked<bool>(
                        of: ctl.engine?.at ?? ctl,
                        pick: () => ctl.before.isNotEmpty || ctl.at >= 5,
                        builder: (_, can, _) => _Round(
                          PhFill.skipBack,
                          'The one before',
                          !can
                              ? null
                              : () {
                                  if (!touched()) return;
                                  ctl.previous();
                                },
                          size: 44,
                          icon2: 20,
                        ),
                      ),
                    _Round(Ph.arrowCounterClockwise, 'Back ${ctl.set.jump} seconds', () {
                      if (!touched()) return;
                      ctl.jump(-ctl.set.jump.toDouble());
                    }),
                    _Round(
                      ctl.playing ? PhFill.pause : (ctl.over ? Ph.repeat : PhFill.play),
                      ctl.playing ? 'Pause' : (ctl.over ? 'Again' : 'Play'),
                      () {
                        if (!touched()) return;
                        ctl.toggle();
                      },
                      size: 68,
                      icon2: 30,
                    ),
                    _Round(Ph.arrowClockwise, 'On ${ctl.set.jump} seconds', () {
                      if (!touched()) return;
                      ctl.jump(ctl.set.jump.toDouble());
                    }),
                    if (ctl.full || wide)
                      _Round(
                        PhFill.skipForward,
                        'The next one',
                        () {
                          if (!touched()) return;
                          if (!ctl.next()) ctl.say('Nothing comes after this.');
                        },
                        size: 44,
                        icon2: 20,
                      ),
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

/// Where the video is, what others watched most, where chapters and sponsors are. Pull it, and pull up for a finer step.
class Timeline extends StatefulWidget {
  const Timeline({super.key, required this.preview});
  final ValueChanged<double?> preview;
  @override
  State<Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<Timeline> {
  double? _to;

  /// Where the finger really is. What is shown holds on to the start of a chapter.
  double _raw = 0;

  @override
  Widget build(BuildContext context) {
    final ctl = context.app.ctl;
    return LayoutBuilder(
      builder: (context, c) {
        double at(double x) => (x / c.maxWidth).clamp(0.0, 1.0) * ctl.length;
        void go(double? t, [double fine = 1]) {
          if (t != null) {
            _raw = t;
            final near = 7 / c.maxWidth * ctl.length / fine;
            final ch = ctl.chapters.where((x) => (x.start - _raw).abs() < near).firstOrNull;
            if (ch != null) t = ch.start;
          }
          setState(() => _to = t);
          widget.preview(t);
        }

        return Semantics(
          slider: true,
          label: 'Place in the video',
          value: clock(ctl.at),
          increasedValue: clock(ctl.at + 10),
          decreasedValue: clock(max(0, ctl.at - 10)),
          onIncrease: () => ctl.jump(10),
          onDecrease: () => ctl.jump(-10),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => ctl.seek(at(d.localPosition.dx)),
            onHorizontalDragStart: (d) => go(at(d.localPosition.dx)),
            onHorizontalDragUpdate: (d) {
              final fine = 1 + max(0.0, -d.localPosition.dy - 30) / 40;
              go((_raw + d.delta.dx / c.maxWidth * ctl.length / fine).clamp(0, ctl.length), fine);
            },
            onHorizontalDragEnd: (_) {
              final t = _to;
              go(null);
              if (t != null) ctl.seek(t);
            },
            onHorizontalDragCancel: () => go(null),
            child: SizedBox(
              height: 38,
              width: double.infinity,
              child: ListenableBuilder(
                listenable: Listenable.merge([ctl.engine?.at, ctl.engine?.loaded]),
                builder: (_, _) => CustomPaint(
                  painter: _TimePainter(
                    at: _to ?? ctl.at,
                    loaded: ctl.engine?.loaded.value ?? 0,
                    length: ctl.length,
                    chapters: ctl.chapters,
                    parts: ctl.set.sponsorBlock ? ctl.parts : const [],
                    heat: ctl.set.heat ? ctl.about?.heat ?? const [] : const [],
                    from: ctl.from,
                    to: ctl.to,
                    pulled: _to != null,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TimePainter extends CustomPainter {
  _TimePainter({
    required this.at,
    required this.loaded,
    required this.length,
    required this.chapters,
    required this.parts,
    required this.heat,
    this.from,
    this.to,
    this.pulled = false,
  });
  final double at, loaded, length;
  final List<Chapter> chapters;
  final List<Part> parts;
  final List<double> heat;
  final double? from, to;
  final bool pulled;
  static const _line = Color(0xFFF2F4F6);

  @override
  void paint(Canvas c, Size s) {
    final l = length <= 0 ? 1.0 : length, y = s.height - 17, h = pulled ? 8.0 : 6.0;
    double x(double t) => (t / l).clamp(0.0, 1.0) * s.width;
    if (heat.length > 3) {
      final p = Path()..moveTo(0, y - 1);
      for (var i = 0; i < heat.length; i++) {
        final a = (i + 0.5) / heat.length * s.width, b = y - 1 - 19 * heat[i].clamp(0, 1);
        if (i == 0) {
          p.lineTo(0, b);
        }
        p.lineTo(a, b);
      }
      p
        ..lineTo(s.width, y - 1 - 19 * heat.last.clamp(0, 1))
        ..lineTo(s.width, y - 1)
        ..close();
      c.drawPath(p, Paint()..color = const Color(0x7DFFFFFF));
    }
    final bar = RRect.fromLTRBR(0, y, s.width, y + h, Radius.circular(h / 2));
    c
      ..save()
      ..clipRRect(bar)
      ..drawRRect(bar, Paint()..color = const Color(0x4DFFFFFF))
      ..drawRect(Rect.fromLTRB(0, y, x(loaded), y + h), Paint()..color = const Color(0x59FFFFFF))
      ..drawRect(Rect.fromLTRB(0, y, x(at), y + h), Paint()..color = _line);
    for (final p in parts) {
      c.drawRect(Rect.fromLTRB(x(p.start), y, max(x(p.end), x(p.start) + 2), y + h), Paint()..color = sponsorYellow);
    }
    for (final ch in chapters.skip(1)) {
      c.drawRect(Rect.fromLTWH(x(ch.start) - 1, y, 2, y + h), Paint()..color = const Color(0xCC0B0C0D));
    }
    if (from != null)
      c.drawRect(Rect.fromLTRB(x(from!), y, x(to ?? from! + l * 0.004), y + h), Paint()..color = Colors.white);
    c.restore();
    final o = Offset(x(at), y + h / 2), r = pulled ? 11.0 : 9.0;
    c
      ..drawCircle(o, r, Paint()..color = Colors.white)
      ..drawCircle(o, r - 4, Paint()..color = _line);
  }

  @override
  bool shouldRepaint(_TimePainter o) =>
      o.at != at ||
      o.loaded != loaded ||
      o.length != length ||
      o.from != from ||
      o.to != to ||
      o.pulled != pulled ||
      !identical(o.chapters, chapters) ||
      !identical(o.parts, parts) ||
      !identical(o.heat, heat);
}

/// What is left of the timeline when the buttons are gone.
class _ThinLine extends StatelessWidget {
  const _ThinLine();
  @override
  Widget build(BuildContext context) {
    final ctl = context.app.ctl;
    return ListenableBuilder(
      listenable: ctl.engine?.at ?? ctl,
      builder: (_, _) => Align(
        alignment: Alignment.bottomLeft,
        heightFactor: 1,
        child: FractionallySizedBox(
          widthFactor: ctl.length <= 0 ? 0 : (ctl.at / ctl.length).clamp(0, 1),
          child: Container(height: 3, color: const Color(0xFFF2F4F6)),
        ),
      ),
    );
  }
}

class _Captions extends StatelessWidget {
  const _Captions({required this.raised});
  final bool raised;
  @override
  Widget build(BuildContext context) {
    final ctl = context.app.ctl, s = ctl.set;
    final edge = ctl.full ? MediaQuery.paddingOf(context) : EdgeInsets.zero;
    return IgnorePointer(
      child: AnimatedPadding(
        duration: YfMotion.quick,
        padding: EdgeInsets.fromLTRB(
          16 + edge.left,
          0,
          16 + edge.right,
          raised ? _underRoom(context) - 14 : (ctl.full ? max(26, edge.bottom + 8) : 12),
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Picked<Line?>(
            of: ctl.engine?.at ?? ctl,
            pick: () => lineAt(ctl.lines, ctl.at),
            builder: (_, l, _) {
              if (l == null) return const SizedBox();
              final style = YfType.strong.copyWith(
                color: Colors.white,
                fontSize: s.captionSize * (ctl.full ? 1.25 : 1),
                height: 1.3,
                shadows: s.captionBox
                    ? null
                    : const [Shadow(blurRadius: 6), Shadow(blurRadius: 2, offset: Offset(0, 1))],
              );
              final t = Text(
                l.text,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: style,
              );
              if (!s.captionBox) return t;
              return DecoratedBox(
                decoration: BoxDecoration(color: const Color(0xCC070809), borderRadius: BorderRadius.circular(10)),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5), child: t),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Jump extends StatelessWidget {
  const _Jump({required this.side, required this.seconds});
  final int side, seconds;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: side < 0 ? Alignment.centerLeft : Alignment.centerRight,
      child: FractionallySizedBox(
        widthFactor: 0.36,
        heightFactor: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0x40FFFFFF),
            borderRadius: side < 0
                ? const BorderRadius.horizontal(right: Radius.elliptical(90, 200))
                : const BorderRadius.horizontal(left: Radius.elliptical(90, 200)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 4,
            children: [
              Icon(side < 0 ? PhFill.rewind : PhFill.fastForward, color: Colors.white, size: 26),
              Text('$seconds seconds', style: YfType.strong.copyWith(color: Colors.white)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// "2×" while the finger rests, and what a swipe up does.
class _HoldNote extends StatelessWidget {
  const _HoldNote({required this.speed, required this.locked, required this.hint});
  final String speed;
  final bool locked, hint;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: context.app.ctl.full ? 18 : 12),
        child: Tag(
          locked ? '$speed locked' : (hint ? '$speed  Swipe up to lock' : speed),
          icon: locked ? PhFill.lockSimple : PhFill.fastForward,
        ),
      ),
    ),
  );
}

/// The picture at the place under the finger. On the timeline it stands over the finger, else in the middle.
class _Preview extends StatelessWidget {
  const _Preview({required this.at, required this.from, required this.onBar});
  final double at, from;
  final bool onBar;
  @override
  Widget build(BuildContext context) {
    final app = context.app, ctl = app.ctl, b = ctl.stream?.storyboard;
    final chapter = ctl.chapters.where((c) => c.start <= at + 0.05).lastOrNull;
    final d = (at - from).round();
    final what = Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (b != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Still(b, at, width: b.width.toDouble()),
          ),
        Tag('${clock(at)}   ${d < 0 ? '−' : '+'}${clock(d.abs())}'),
        if (chapter != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(
              chapter.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: YfType.caption.copyWith(color: Colors.white, shadows: const [Shadow(blurRadius: 5)]),
            ),
          ),
      ],
    );
    final edge = ctl.full ? MediaQuery.paddingOf(context) : EdgeInsets.zero;
    return IgnorePointer(
      child: onBar
          ? CustomSingleChildLayout(
              delegate: _OverBar(
                part: ctl.length <= 0 ? 0 : (at / ctl.length).clamp(0, 1),
                left: 14 + edge.left,
                right: 14 + edge.right,
                bottom: _underRoom(context) - 46,
              ),
              // Over a small video there is less room for it.
              child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.bottomCenter, child: what),
            )
          : Center(child: what),
    );
  }
}

/// Puts the small picture over its place on the timeline, but never over the edge.
class _OverBar extends SingleChildLayoutDelegate {
  const _OverBar({required this.part, required this.left, required this.right, required this.bottom});
  final double part, left, right, bottom;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) =>
      BoxConstraints(maxWidth: c.maxWidth - left - right, maxHeight: max(40, c.maxHeight - bottom - 6));

  @override
  Offset getPositionForChild(Size s, Size child) {
    final x = left + part * (s.width - left - right) - child.width / 2;
    return Offset(x.clamp(left, max(left, s.width - right - child.width)), s.height - bottom - child.height);
  }

  @override
  bool shouldRelayout(_OverBar o) => o.part != part || o.left != left || o.right != right || o.bottom != bottom;
}

class _Level extends StatelessWidget {
  const _Level({required this.value, required this.sun});
  final double value;
  final bool sun;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: sun ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 46),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Icon(
              sun ? PhFill.sun : (value == 0 ? PhFill.speakerSlash : PhFill.speakerHigh),
              color: Colors.white,
              size: 24,
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: Container(
                width: 10,
                height: 130,
                color: const Color(0x59FFFFFF),
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: value,
                  child: const ColoredBox(color: Colors.white, child: SizedBox.expand()),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Locked extends StatelessWidget {
  const _Locked({required this.shown});
  final bool shown;
  @override
  Widget build(BuildContext context) => shown
      ? Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 34),
            child: YfPress(
              onTap: () => context.app.ctl.setLocked(false),
              radius: 16,
              color: overPicture,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    const Icon(PhFill.lockSimple, size: 19, color: Colors.white),
                    Text('Unlock the buttons', style: YfType.strong.copyWith(color: Colors.white)),
                  ],
                ),
              ),
            ),
          ),
        )
      : const SizedBox();
}

/// What can be decided now: skip a part, or what follows when the video is over.
class _Corner extends StatelessWidget {
  const _Corner({required this.low});
  final bool low;
  @override
  Widget build(BuildContext context) {
    final ctl = context.app.ctl;
    final edge = ctl.full ? MediaQuery.paddingOf(context) : EdgeInsets.zero;
    return ListenableBuilder(
      listenable: Listenable.merge([ctl.offer, ctl.coming]),
      builder: (_, _) {
        final p = ctl.offer.value, v = ctl.coming.value;
        if (p == null && v == null) return const SizedBox();
        return Align(
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              0,
              14 + edge.right,
              low ? max(14, edge.bottom) : (ctl.full ? _underRoom(context) : 72),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 8,
              children: [
                if (p != null)
                  YfPress(
                    onTap: () => ctl.skip(p),
                    radius: 14,
                    color: const Color(0xF2F2F4F6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Text('Skip ${p.kind.said}', style: YfType.strong.copyWith(color: const Color(0xFF121416))),
                    ),
                  ),
                if (v != null) _Coming(v),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The video that follows by itself in a few seconds. A tap plays it now, and the cross stays here.
class _Coming extends StatelessWidget {
  const _Coming(this.v);
  final Video v;

  @override
  Widget build(BuildContext context) {
    final app = context.app, ctl = app.ctl;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 290),
      child: YfPress(
        onTap: () => ctl.next(byItself: true),
        label: 'Play ${app.rules.title(v)} now',
        radius: 16,
        color: const Color(0xF2121416),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(width: 78, height: 44, child: Pic(v.mine ? null : v.thumb)),
              ),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Picked<int>(
                      of: ctl.engine?.at ?? ctl,
                      pick: () => max(1, (ctl.length - ctl.at).ceil()),
                      builder: (_, left, _) =>
                          Text('Next in $left', style: YfType.numberSmall.copyWith(color: const Color(0xFFA8AEB4))),
                    ),
                    Text(
                      app.rules.title(v),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.strong.copyWith(fontSize: 14, color: Colors.white),
                    ),
                  ],
                ),
              ),
              YfIconButton(icon: Ph.x, label: 'Stay here', iconColor: Colors.white, onTap: ctl.stay),
            ],
          ),
        ),
      ),
    );
  }
}

class _Elsewhere extends StatelessWidget {
  const _Elsewhere(this.icon, this.text);
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ColoredBox(
      color: const Color(0xFF0B0C0D),
      child: LayoutBuilder(
        builder: (_, c) => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 8,
          children: [
            Icon(icon, color: const Color(0xFFF2F4F6), size: c.maxHeight < 90 ? 20 : 34),
            if (c.maxHeight > 90) Text(text, style: YfType.strong.copyWith(color: Colors.white)),
          ],
        ),
      ),
    ),
  );
}

class _Broken extends StatelessWidget {
  const _Broken(this.f, {this.onSmall});
  final Failure f;
  final VoidCallback? onSmall;
  @override
  Widget build(BuildContext context) {
    final ctl = context.app.ctl;
    final final_ = f.kind == Trouble.video;
    return ColoredBox(
      color: const Color(0xFF111315),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                Text(
                  f.say,
                  textAlign: TextAlign.center,
                  style: YfType.title.copyWith(color: Colors.white),
                ),
                if (f.kind == Trouble.breather || f.kind == Trouble.offline)
                  Text(
                    f.kind == Trouble.offline
                        ? 'It goes on by itself when the internet is back.'
                        : 'yfvp waits a moment, so it does not get worse. Another network often helps at once.',
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    style: YfType.caption.copyWith(color: const Color(0xFFA8AEB4)),
                  ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (!final_) _pill('Try again', ctl.again),
                    if (ctl.video?.mine == false) _pill('Open on YouTube', () => openOutside(ctl.video!.link(ctl.at))),
                    if (ctl.upNext != null) _pill('Next video', ctl.next),
                  ],
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.topLeft,
            child: YfIconButton(icon: Ph.caretDown, label: 'Make it small', iconColor: Colors.white, onTap: onSmall),
          ),
        ],
      ),
    );
  }

  Widget _pill(String t, void Function() f) => YfPress(
    onTap: f,
    radius: 14,
    color: const Color(0xFF30343A),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Text(t, style: YfType.strong.copyWith(color: Colors.white)),
    ),
  );
}

/// Only the sound: the bars move with it.
class Listening extends StatefulWidget {
  const Listening({super.key, required this.playing});
  final bool playing;
  @override
  State<Listening> createState() => _ListeningState();
}

class _ListeningState extends State<Listening> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 3));

  void _sync() => widget.playing && !context.yfCalm ? _c.repeat() : _c.stop();
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(Listening o) {
    super.didUpdateWidget(o);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF33383D),
    child: Center(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            for (var i = 0; i < 13; i++)
              Container(
                width: 6,
                height: 12 + 34 * (0.5 + 0.5 * sin(_c.value * 2 * pi * (1 + i % 3) + i * 1.7)).abs(),
                decoration: BoxDecoration(color: const Color(0xD9FFFFFF), borderRadius: BorderRadius.circular(3)),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The short message at the bottom.
class NoteBar extends StatelessWidget {
  const NoteBar(this.note, {super.key, this.onPicture = false});
  final ValueNotifier<Note?> note;
  final bool onPicture;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: note,
    builder: (context, n, _) {
      final light = onPicture || context.yf.isDark;
      return AnimatedSwitcher(
        duration: context.yfCalm ? Duration.zero : YfMotion.quick,
        child: n == null
            ? const SizedBox()
            : Semantics(
                key: ObjectKey(n),
                liveRegion: true,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: light ? const Color(0xFFF2F4F6) : const Color(0xFF121416),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, n.action == null ? 16 : 4, 0),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                n.text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: YfType.strong.copyWith(
                                  fontSize: 14,
                                  color: light ? const Color(0xFF121416) : Colors.white,
                                ),
                              ),
                            ),
                          ),
                          if (n.action != null)
                            YfPress(
                              onTap: () {
                                note.value = null;
                                n.run?.call();
                              },
                              radius: 12,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                child: Text(
                                  n.action!,
                                  style: YfType.strong.copyWith(
                                    fontSize: 14,
                                    color: light ? const Color(0xFF16181B) : const Color(0xFFF2F4F6),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      );
    },
  );
}
