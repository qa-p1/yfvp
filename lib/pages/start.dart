import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../ui/app.dart';
import '../ui/menu.dart';
import 'bring.dart';
import 'sign_in.dart';

/// The first thing anybody sees, once.
class StartPage extends StatelessWidget {
  const StartPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app;
    void done([Widget? then]) {
      app.lib.set((s) => s.welcomed = true);
      if (then != null) WidgetsBinding.instance.addPostFrameCallback((_) => openPageOf(app, then));
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            // A phone on its side has less room than this needs. Then it scrolls.
            child: LayoutBuilder(
              builder: (context, room) => SingleChildScrollView(
                child: SizedBox(
                  height: max(room.maxHeight, 470),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 16,
                      children: [
                        const Align(alignment: Alignment.centerLeft, child: YfWordmark('yfvp')),
                        Expanded(
                          child: ClipRRect(borderRadius: BorderRadius.circular(YfRadii.picture), child: const Ridge()),
                        ),
                        Text('Every video. None of the noise.', style: YfType.display.copyWith(color: p.ink)),
                        Text(
                          'No ads, no Shorts unless you want them, and it keeps playing when you leave. Free, private, on all your devices.',
                          style: YfType.body.copyWith(color: p.inkSoft),
                        ),
                        YfPrimaryButton(
                          label: 'Bring my YouTube with me',
                          icon: Ph.user,
                          onTap: () => done(const SignInPage()),
                        ),
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: YfQuietButton(
                                label: 'Use a file',
                                onPage: true,
                                onTap: () => done(const BringPage()),
                              ),
                            ),
                            Expanded(
                              child: YfQuietButton(label: 'Start fresh', onPage: true, onTap: done),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Somebody walks across the hills.
class Ridge extends StatefulWidget {
  const Ridge({super.key});
  @override
  State<Ridge> createState() => _RidgeState();
}

class _RidgeState extends State<Ridge> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 40));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.yfCalm) {
      _c.value = 0.2;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _RidgePainter(_c), child: const SizedBox.expand()),
  );
}

class _RidgePainter extends CustomPainter {
  _RidgePainter(this.t) : super(repaint: t);
  final Animation<double> t;

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height, u = min(w, h) / 100, x = t.value;
    Paint f(int color) => Paint()..color = Color(color);
    c.drawRect(Offset.zero & s, f(0xFFD5D9DC));
    c.drawCircle(Offset(w * 0.8, h * 0.27), 12 * u, f(0xFFFFFFFF));
    Path hill(double base, double height, double waves, double shift) {
      final p = Path()..moveTo(0, h);
      for (var i = 0; i <= 60; i++) {
        final a = i / 60;
        p.lineTo(a * w, base - height * (0.5 + 0.5 * sin(a * waves + shift)));
      }
      return p
        ..lineTo(w, h)
        ..close();
    }

    final top = Offset(w * 0.5, h * 0.2);
    c.drawPath(
      Path()
        ..moveTo(-w * 0.1, h * 0.8)
        ..lineTo(top.dx, top.dy)
        ..lineTo(w * 1.1, h * 0.8)
        ..close(),
      f(0xFF9DA3A8),
    );
    c.drawPath(
      Path()
        ..moveTo(top.dx, top.dy)
        ..lineTo(top.dx + w * 0.1, top.dy + h * 0.1)
        ..lineTo(top.dx + w * 0.04, top.dy + h * 0.085)
        ..lineTo(top.dx, top.dy + h * 0.13)
        ..lineTo(top.dx - w * 0.045, top.dy + h * 0.085)
        ..lineTo(top.dx - w * 0.1, top.dy + h * 0.1)
        ..close(),
      f(0xFFFFFFFF),
    );
    c.drawPath(hill(h * 0.72, h * 0.1, 5, 1), f(0xFF787F85));
    double ground(double a) => h * 0.86 - h * 0.09 * (0.5 + 0.5 * sin(a * 4 + 2));
    for (var i = 0; i < 7; i++) {
      final a = ((i / 6 - x * 0.4) % 1.2) - 0.1, y = ground(a) + 2 * u, k = (10 + i % 3 * 3) * u;
      c.drawPath(
        Path()
          ..moveTo(a * w, y - k * 1.7)
          ..lineTo(a * w + k * 0.4, y)
          ..lineTo(a * w - k * 0.4, y)
          ..close(),
        f(0xFF2A2E32),
      );
    }
    c.drawPath(hill(h * 0.86, h * 0.09, 4, 2), f(0xFF50565B));
    c.drawRect(Rect.fromLTRB(0, h * 0.95, w, h), f(0xFF33383D));
    // The walker.
    final a = 0.3 + 0.02 * sin(x * 2 * pi),
        step = sin(x * 2 * pi * 40),
        o = Offset(a * w, ground(a) + 1.5 * u - (step.abs()) * 0.8 * u);
    final leg = Paint()
      ..color = const Color(0xFF121416)
      ..strokeWidth = 2.6 * u
      ..strokeCap = StrokeCap.round;
    c
      ..drawLine(o - Offset(0, 7 * u), o + Offset(2.6 * u * step, 0), leg)
      ..drawLine(o - Offset(0, 7 * u), o - Offset(2.6 * u * step, 0), leg)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: o - Offset(4 * u, 11.5 * u), width: 6 * u, height: 8.5 * u),
          Radius.circular(2 * u),
        ),
        f(0xFF121416),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: o - Offset(0, 11.5 * u), width: 6 * u, height: 10 * u),
          Radius.circular(2.6 * u),
        ),
        f(0xFFFFFFFF),
      )
      ..drawCircle(o - Offset(0, 19 * u), 3.3 * u, f(0xFFC2C7CB))
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: o - Offset(0, 21.8 * u), width: 7 * u, height: 2.6 * u),
          Radius.circular(1.2 * u),
        ),
        f(0xFF121416),
      )
      ..drawLine(
        o + Offset(3 * u, -12 * u),
        o + Offset((7 + step) * u, 0),
        Paint()
          ..color = const Color(0xFFE2E5E8)
          ..strokeWidth = 1.1 * u,
      );
  }

  @override
  bool shouldRepaint(_RidgePainter o) => false;
}
