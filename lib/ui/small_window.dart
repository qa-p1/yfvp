import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart' show DragToResizeArea;
import 'package:yf_kit/yf_kit.dart';

import '../system/desk.dart';
import 'app.dart';

/// What lies over the picture while yfvp is a small window over other apps on a computer. It shows its buttons to a pointer that
/// moves over it, and is held anywhere to move it.
class SmallWindow extends StatefulWidget {
  const SmallWindow({super.key});
  @override
  State<SmallWindow> createState() => _SmallWindowState();
}

class _SmallWindowState extends State<SmallWindow> {
  bool _on = false;
  Timer? _hide;

  void _seen([bool on = true]) {
    _hide?.cancel();
    if (on) _hide = Timer(const Duration(milliseconds: 2500), () => _seen(false));
    if (on != _on && mounted) setState(() => _on = on);
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, ctl = app.ctl, live = ctl.video?.live ?? false;
    Widget b(IconData i, String l, VoidCallback f, {double size = 34, double icon = 18}) => YfPress(
      onTap: f,
      label: l,
      radius: size / 2,
      color: const Color(0x9E0B0C0D),
      child: SizedBox.square(
        dimension: size,
        child: Icon(i, size: icon, color: Colors.white),
      ),
    );
    void large() => unawaited(ctl.engine?.setSmall(false));
    return DragToResizeArea(
      resizeEdgeSize: 6,
      child: MouseRegion(
        onHover: (_) => _seen(),
        onExit: (_) => _seen(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: ctl.toggle,
          onDoubleTap: large,
          onPanStart: (_) => switch (app.device) {
            final Desk d => d.drag(),
            _ => null,
          },
          child: IgnorePointer(
            ignoring: !_on,
            child: AnimatedOpacity(
              opacity: _on ? 1 : 0,
              duration: context.yfCalm ? Duration.zero : YfMotion.quick,
              child: DecoratedBox(
                decoration: const BoxDecoration(color: Color(0x59070809)),
                child: Stack(
                  children: [
                    Positioned(top: 8, left: 8, child: b(Ph.x, 'Close', ctl.close)),
                    Positioned(top: 8, right: 8, child: b(Ph.arrowsOut, 'Back to the window', large)),
                    Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 12,
                        children: [
                          if (!live)
                            b(
                              Ph.arrowCounterClockwise,
                              'Back ${ctl.set.jump} seconds',
                              () => ctl.jump(-ctl.set.jump.toDouble()),
                            ),
                          b(
                            ctl.playing ? PhFill.pause : PhFill.play,
                            ctl.playing ? 'Pause' : 'Play',
                            ctl.toggle,
                            size: 46,
                            icon: 22,
                          ),
                          if (!live)
                            b(Ph.arrowClockwise, 'On ${ctl.set.jump} seconds', () => ctl.jump(ctl.set.jump.toDouble())),
                        ],
                      ),
                    ),
                    if (!live)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LayoutBuilder(
                          builder: (_, c) => GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (d) => ctl.seek(ctl.length * d.localPosition.dx / c.maxWidth),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: ColoredBox(
                                color: const Color(0x59FFFFFF),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  heightFactor: 1,
                                  child: ListenableBuilder(
                                    listenable: ctl.engine?.at ?? ctl,
                                    builder: (_, _) => Container(
                                      width: ctl.length <= 0 ? 0 : c.maxWidth * (ctl.at / ctl.length).clamp(0, 1),
                                      height: 4,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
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
      ),
    );
  }
}
