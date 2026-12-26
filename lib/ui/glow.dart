import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../player/ctl.dart';
import 'app.dart';
import 'brand.dart';

/// The colours of the video, blurred over the whole page and fading out on the way down. They follow the video: the picture
/// comes from the small preview pictures that are there for the timeline anyway, so nothing more is loaded for it.
///
/// On the whole screen it stands behind the video, in the room that the video leaves free.
class Glow extends StatefulWidget {
  const Glow({super.key, this.whole = false});

  /// Behind the whole screen, not behind the page. Each of the two rests while the other one is seen.
  final bool whole;

  static final _themes = {
    for (final b in Brightness.values)
      b: lookOf(
        b == Brightness.dark
            ? yfvp.dark.copyWith(
                surface: const Color(0x1FFFFFFF),
                raised: const Color(0x17FFFFFF),
                accentSoft: const Color(0x33FFFFFF),
                line: const Color(0x40FFFFFF),
                inkSoft: const Color(0xFFC3C8CD),
              )
            : yfvp.light.copyWith(
                surface: const Color(0xA6FFFFFF),
                raised: const Color(0x5CFFFFFF),
                accentSoft: const Color(0xB3FFFFFF),
                line: const Color(0x2E121416),
                inkSoft: const Color(0xFF3C4045),
              ),
      ),
  };

  /// Cards and buttons on top of it let it through.
  static Widget through(BuildContext context, {required bool on, required Widget child}) =>
      on ? Theme(data: _themes[context.yf.brightness]!, child: child) : child;

  @override
  State<Glow> createState() => _GlowState();
}

class _GlowState extends State<Glow> with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  late final Ctl ctl;
  ui.Image? _old, _now;
  (String, int, int)? _of;
  String? _sheetOf;
  ui.Image? _sheet;

  /// The video whose own picture was shown, and the one that has no small pictures to give.
  String? _first, _lost;
  bool _busy = false;
  Listenable? _at;
  Timer? _soon;

  @override
  void initState() {
    super.initState();
    // At once: it can be gone again before it began, and then there is nobody to ask any more.
    ctl = context.app.ctl;
    // On an iPhone the picture still flies while the screen turns, and what stands behind it is not seen yet.
    if (widget.whole) {
      _soon = Timer(const Duration(milliseconds: 500), _begin);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
    }
  }

  void _begin() {
    if (!mounted) return;
    ctl.addListener(_look);
    _look();
  }

  @override
  void dispose() {
    _soon?.cancel();
    ctl.removeListener(_look);
    _at?.removeListener(_look);
    _fade.dispose();
    for (final i in [_old, _now, _sheet]) {
      i?.dispose();
    }
    super.dispose();
  }

  Future<void> _look() async {
    if (!mounted) return;
    final at = ctl.engine?.at;
    if (!identical(at, _at)) {
      _at?.removeListener(_look);
      (_at = at)?.addListener(_look);
    }
    final v = ctl.video;
    if (v == null || v.mine || _busy || _fade.isAnimating || !ctl.shown || ctl.full != widget.whole) return;
    // The picture of the video is there at once. The small ones from inside the video take over when they have come.
    final b = v.live || _of == null || _lost == v.id || _first != v.id ? null : ctl.stream?.storyboard;
    final f = b?.at(ctl.at);
    final of = f == null ? (v.thumb, 0, 0) : (f.url, f.col, f.row);
    if (of == _of) return;
    _busy = true;
    final pictures = context.app.pictures, calm = context.yfCalm;
    try {
      if (_sheetOf != of.$1) {
        final c = await ui.instantiateImageCodec(await pictures.get(of.$1));
        _sheet?.dispose();
        _sheet = (await c.getNextFrame()).image;
        _sheetOf = of.$1;
      }
      final s = _sheet!;
      final from = b == null
          ? Rect.fromLTWH(0, 0, s.width.toDouble(), s.height.toDouble())
          : Rect.fromLTWH(
              of.$2 * b.width.toDouble(),
              of.$3 * b.height.toDouble(),
              b.width.toDouble(),
              b.height.toDouble(),
            );
      final next = await _blurred(s, from);
      if (!mounted) return next.dispose();
      _old?.dispose();
      setState(() {
        _old = _now;
        _now = next;
      });
      _of = of;
      _first = v.id;
      calm ? _fade.value = 1 : await _fade.forward(from: 0).orCancel;
    } on Object {
      // The page is as good without it, or with the picture that is there.
      if (b == null) {
        _of = of;
        _first = v.id;
      } else {
        _lost = v.id;
      }
    } finally {
      _busy = false;
    }
  }

  /// Blurred once and very small. Drawing it large afterwards costs next to nothing, so it doesn't eat the battery.
  static Future<ui.Image> _blurred(ui.Image s, Rect from) async {
    const w = 72.0, h = 96.0;
    final r = ui.PictureRecorder();
    Canvas(r)
      ..clipRect(const Rect.fromLTWH(0, 0, w, h))
      ..drawImageRect(
        s,
        from.deflate(1),
        const Rect.fromLTWH(-6, -6, w + 12, h + 12),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..imageFilter = ui.ImageFilter.blur(sigmaX: 9, sigmaY: 11, tileMode: TileMode.clamp),
      );
    final p = r.endRecording();
    try {
      return await p.toImage(w.toInt(), h.toInt());
    } finally {
      p.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _GlowPainter(_old, _now, _fade, dark: context.yf.isDark, whole: widget.whole),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.old, this.now, this.t, {required this.dark, required this.whole}) : super(repaint: t);
  final ui.Image? old, now;
  final Animation<double> t;
  final bool dark, whole;

  /// More colour, and never so light or so dark that the words on top can't be read: even a white picture stays dim in the
  /// dark look, and even a black one stays light in the light look.
  static ColorFilter _tame(double sat, double scale, double lift) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    double k(double w, bool own) => scale * (w * (1 - sat) + (own ? sat : 0));
    return ColorFilter.matrix([
      k(r, true), k(g, false), k(b, false), 0, lift, //
      k(r, false), k(g, true), k(b, false), 0, lift,
      k(r, false), k(g, false), k(b, true), 0, lift,
      0, 0, 0, 1, 0,
    ]);
  }

  static const _down = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: [0, 0.34, 0.62, 0.84, 1],
    colors: [Color(0xFFFFFFFF), Color(0xF2FFFFFF), Color(0x99FFFFFF), Color(0x38FFFFFF), Color(0x00FFFFFF)],
  );

  /// Brightest beside the video, and darker towards the edges of the screen, as if the light came from the video.
  static LinearGradient _out(Size s) => LinearGradient(
    begin: s.width > s.height ? Alignment.centerLeft : Alignment.topCenter,
    end: s.width > s.height ? Alignment.centerRight : Alignment.bottomCenter,
    stops: const [0, 0.2, 0.8, 1],
    colors: const [Color(0x66FFFFFF), Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x66FFFFFF)],
  );

  static final _light = _tame(2.1, 0.36, 160), _dark = _tame(1.8, 0.46, 0), _bright = _tame(1.6, 0.8, 0);

  @override
  void paint(Canvas c, Size s) {
    if (now == null) return;
    final all = Offset.zero & s;
    void put(ui.Image i, double a) => c.drawImageRect(
      i,
      Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()),
      all,
      Paint()
        ..filterQuality = FilterQuality.high
        ..color = Color.fromRGBO(0, 0, 0, a),
    );
    c.saveLayer(
      all,
      Paint()
        ..color = const Color.fromRGBO(0, 0, 0, 0.92)
        // No words stand on it beside the video, so there it may shine.
        ..colorFilter = whole
            ? _bright
            : dark
            ? _dark
            : _light,
    );
    final v = Curves.easeInOut.transform(t.value);
    if (old != null && v < 1) put(old!, 1);
    put(now!, v);
    c
      ..drawRect(
        all,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = (whole ? _out(s) : _down).createShader(all),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_GlowPainter o) => o.now != now || o.old != old || o.dark != dark;
}
