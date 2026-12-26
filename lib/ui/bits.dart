import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../data/faces.dart';
import '../youtube/models.dart';
import 'app.dart';
import 'brand.dart';
import 'menu.dart';
import 'web_image.dart';

/// A picture from the internet. It comes softly, and when the internet was away it tries again by itself.
class Pic extends StatefulWidget {
  const Pic(this.url, {super.key, this.other, this.fit = BoxFit.cover, this.empty, this.width, this.onGone});
  final String? url;
  final String? other;
  final BoxFit fit;
  final Widget? empty;

  /// How wide it is shown, for pictures that come much larger than that.
  final double? width;

  /// There is no picture at this address.
  final VoidCallback? onGone;

  @override
  State<Pic> createState() => _PicState();
}

class _PicState extends State<Pic> {
  int _turn = 0;
  ValueNotifier<int>? _back;

  void _stop() {
    _back?.removeListener(_again);
    _back = null;
  }

  void _again() {
    _stop();
    if (mounted) setState(() => _turn++);
  }

  @override
  void didUpdateWidget(Pic old) {
    super.didUpdateWidget(old);
    if (old.url == widget.url) return;
    _stop();
    _turn = 0;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _failed(Object e) {
    if (e is Failure) {
      _back ??= context.app.pictures.back..addListener(_again);
    } else if (e is HttpException && widget.onGone != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? widget.onGone!() : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hole = widget.empty ?? ColoredBox(color: context.yf.line);
    if (widget.url == null) return hole;
    final w = widget.width;
    return Image(
      image: WebImage(
        context.app.pictures,
        widget.url!,
        other: widget.other,
        // In steps, so that a window that is pulled larger does not read it again with every pixel.
        width: w == null ? null : (w * MediaQuery.devicePixelRatioOf(context) / 64).ceil() * 64,
        turn: _turn,
      ),
      fit: widget.fit,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      frameBuilder: (context, child, frame, now) => now
          ? child
          : Stack(
              fit: StackFit.passthrough,
              children: [
                hole,
                AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: context.yfCalm ? Duration.zero : const Duration(milliseconds: 180),
                  child: child,
                ),
              ],
            ),
      errorBuilder: (_, e, _) {
        _failed(e);
        return hole;
      },
    );
  }
}

/// Draws itself anew only when what [pick] says is another thing. The place in a video changes many times a second, and what
/// is written about it once.
class Picked<T> extends StatefulWidget {
  const Picked({super.key, required this.of, required this.pick, required this.builder, this.child});
  final Listenable of;
  final T Function() pick;
  final Widget Function(BuildContext context, T value, Widget? child) builder;
  final Widget? child;
  @override
  State<Picked<T>> createState() => _PickedState<T>();
}

class _PickedState<T> extends State<Picked<T>> {
  late T _now;

  void _look() {
    if (widget.pick() != _now) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.of.addListener(_look);
  }

  @override
  void didUpdateWidget(Picked<T> old) {
    super.didUpdateWidget(old);
    if (identical(old.of, widget.of)) return;
    old.of.removeListener(_look);
    widget.of.addListener(_look);
  }

  @override
  void dispose() {
    widget.of.removeListener(_look);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now = widget.pick(), widget.child);
}

/// The small picture from one place inside a video. Many of them lie in one large picture, so it is loaded once.
class Still extends StatelessWidget {
  const Still(this.board, this.at, {super.key, required this.width});
  final Storyboard board;
  final double at, width;

  @override
  Widget build(BuildContext context) {
    final f = board.at(at), k = width / board.width, h = board.height * k;
    return SizedBox(
      width: width,
      height: h,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: Transform.translate(
            offset: Offset(-f.col * width, -f.row * h),
            child: SizedBox(
              width: width * board.cols,
              child: Pic(f.url, fit: BoxFit.fitWidth, empty: const SizedBox()),
            ),
          ),
        ),
      ),
    );
  }
}

/// The round picture of a channel, and its first letter until that has come.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.url, this.id, this.of, this.size = 40});
  final String name;
  final String? url;

  /// Of the channel. With it the picture is found when the list did not bring one.
  final String? id;

  /// A video of the channel, for lists that do not even say which channel it is.
  final Video? of;
  final double size;

  @override
  Widget build(BuildContext context) {
    final faces = context.app.faces, known = id != null && id!.isNotEmpty;
    if (!known && of == null) return _round(context, url, null);
    if (known) faces.learn(id, url);
    return ListenableBuilder(
      listenable: faces,
      builder: (context, _) {
        final own = known ? id! : faces.owner(of!);
        final u = url != null && !faces.isGone(url!) ? Faces.sized(url!) : (known ? faces.of(id!) : faces.face(of!));
        return _round(context, u, own == null || u == null ? null : () => faces.gone(own, u));
      },
    );
  }

  Widget _round(BuildContext context, String? url, VoidCallback? onGone) {
    final p = context.yf;
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: Pic(
          url,
          onGone: onGone,
          empty: ColoredBox(
            color: p.accentSoft,
            child: Center(
              child: Text(
                name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                style: YfType.strong.copyWith(fontSize: size * 0.42, color: p.accentText),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small dark label on a picture.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = overPicture, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (icon != null) Icon(icon, size: 13, color: Colors.white),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: YfType.numberSmall.weight(600).copyWith(color: Colors.white, height: 1.2),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The picture of a video, with its length and how much was watched.
class VideoThumb extends StatelessWidget {
  const VideoThumb(this.v, {super.key, this.radius = YfRadii.card, this.big = false});
  final Video v;
  final double radius;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app;
    final seen = app.lib.seen[v.id];
    final part = seen?.part ?? 0;
    final inset = big ? 9.0 : 5.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (v.mine)
              ColoredBox(
                color: p.accentSoft,
                child: Icon(Ph.filmStrip, color: p.accentText, size: big ? 44 : 26),
              )
            else
              Pic(big ? v.thumbBig : v.thumb, other: v.thumb),
            Positioned(
              right: inset,
              bottom: inset,
              child: v.live
                  ? const Tag('Live', icon: PhFill.broadcast)
                  : v.soon
                  ? Tag(v.atText ?? 'Soon')
                  : v.seconds != null
                  ? Tag(clock(v.seconds!), icon: v.short ? Ph.lightning : null)
                  : v.short
                  ? const Tag('Short')
                  : const SizedBox(),
            ),
            if (app.lib.saved[v.id]?.done ?? false)
              Positioned(
                left: inset,
                bottom: inset,
                child: const Tag('Saved', icon: Ph.downloadSimple),
              ),
            if (part > 0.01)
              Align(
                alignment: Alignment.bottomLeft,
                child: FractionallySizedBox(
                  widthFactor: (seen!.done ? 1.0 : part).clamp(0.02, 1),
                  child: Container(
                    height: big ? 5 : 4,
                    decoration: const BoxDecoration(
                      // Over a picture, so white in both looks, with a dark edge for white pictures.
                      color: Colors.white,
                      boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 5)],
                      borderRadius: BorderRadius.horizontal(right: Radius.circular(3)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String factsOf(Video v, {bool channel = true}) => [
  if (channel && v.channel.isNotEmpty) v.channel,
  if (v.live && v.views != null)
    '${count(v.views!)} watching'
  else if (v.views != null && v.views! > 0)
    views(v.views!),
  if (v.at != null) ago(v.at!),
].join(', ');

/// One video in a feed.
class VideoCard extends StatelessWidget {
  const VideoCard(this.v, {super.key, this.inChannel = false});
  final Video v;
  final bool inChannel;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app;
    void open() => app.ctl.open(v);
    void menu() => showVideoMenu(context, v);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        YfPress(
          onTap: open,
          onLongPress: menu,
          radius: YfRadii.card,
          label: 'Play ${app.rules.title(v)}',
          child: VideoThumb(v, big: true),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!inChannel && v.channel.isNotEmpty) ...[
              Semantics(
                button: true,
                label: 'Open ${v.channel}',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => openChannelOf(context, v),
                  onLongPress: menu,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10, top: 1, bottom: 8),
                    child: Avatar(name: v.channel, url: v.avatar, id: v.channelId, of: v, size: 38),
                  ),
                ),
              ),
            ],
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: open,
                onLongPress: menu,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      app.rules.title(v),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.strong.copyWith(color: p.ink),
                    ),
                    Text(
                      factsOf(v, channel: !inChannel),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.caption.copyWith(color: p.inkSoft),
                    ),
                  ],
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(10, -8),
              child: YfIconButton(icon: Ph.dotsThree, label: 'More for this video', onTap: menu),
            ),
          ],
        ),
      ],
    );
  }
}

/// One video in a list: a small picture and two lines.
class VideoRow extends StatelessWidget {
  const VideoRow(this.v, {super.key, this.line, this.trailing, this.onTap, this.width = 148});
  final Video v;
  final String? line;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app;
    return Row(
      children: [
        Expanded(
          child: YfPress(
            onTap: onTap ?? () => app.ctl.open(v),
            onLongPress: () => showVideoMenu(context, v),
            radius: 14,
            child: Row(
              spacing: 12,
              children: [
                SizedBox(width: width, child: VideoThumb(v, radius: 14)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(
                        app.rules.title(v),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.strong.copyWith(color: p.ink),
                      ),
                      Text(
                        line ?? factsOf(v),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.caption.copyWith(color: p.inkSoft),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        trailing ??
            YfIconButton(icon: Ph.dotsThree, label: 'More for this video', onTap: () => showVideoMenu(context, v)),
      ],
    );
  }
}

/// What went wrong, in plain words, and one thing to do about it.
class TroubleCard extends StatelessWidget {
  const TroubleCard(this.f, {super.key, this.again});
  final Failure f;
  final VoidCallback? again;

  @override
  Widget build(BuildContext context) => YfEmpty(
    icon: switch (f.kind) {
      Trouble.offline => Ph.wifiSlash,
      Trouble.breather => Ph.hourglass,
      Trouble.signIn => Ph.user,
      _ => Ph.warningCircle,
    },
    title: f.say,
    detail: switch (f.kind) {
      Trouble.offline => 'What you saved on this device still plays.',
      Trouble.breather =>
        'yfvp stops asking for a moment, so it does not get worse. Another network often helps at once.',
      _ => '',
    },
    action: again == null
        ? null
        : YfQuietButton(label: 'Try again', icon: Ph.arrowClockwise, expand: false, onTap: again),
  );
}

class Waiting extends StatelessWidget {
  const Waiting({super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(28),
    child: Center(
      child: SizedBox.square(
        dimension: 26,
        child: CircularProgressIndicator(strokeWidth: 3, color: context.yf.accent, strokeCap: StrokeCap.round),
      ),
    ),
  );
}

/// Grey shapes where videos will stand, so that the page has its form before they come.
class Holes extends StatefulWidget {
  const Holes({super.key, this.rows = false, this.count = 3});

  /// A small picture with lines beside it, instead of a large one with lines below.
  final bool rows;
  final int count;
  @override
  State<Holes> createState() => _HolesState();
}

class _HolesState extends State<Holes> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.yfCalm ? _c.stop() : _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.yf.line;
    Widget line(double part) => Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: part,
        child: Container(
          height: 13,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(7)),
        ),
      ),
    );
    Widget picture(double r) => AspectRatio(
      aspectRatio: 16 / 9,
      child: DecoratedBox(
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(r)),
      ),
    );
    final words = Expanded(
      child: Column(spacing: 9, crossAxisAlignment: CrossAxisAlignment.start, children: [line(0.92), line(0.5)]),
    );
    Widget one() => widget.rows
        ? Row(
            spacing: 12,
            children: [
              SizedBox(width: 148, child: picture(14)),
              words,
            ],
          )
        : Column(
            spacing: 12,
            children: [
              picture(YfRadii.card),
              Row(
                spacing: 10,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                  ),
                  words,
                ],
              ),
            ],
          );
    return Semantics(
      label: 'Loading',
      child: ExcludeSemantics(
        child: FadeTransition(
          opacity: Tween(begin: 1.0, end: 0.45).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
          child: LayoutBuilder(
            builder: (_, box) {
              final cols = VideoGrid.columns(box.maxWidth);
              return Column(
                spacing: widget.rows ? 16 : 22,
                children: [
                  for (var r = 0; r < widget.count; r++)
                    if (cols == 1)
                      one()
                    else
                      Row(spacing: 16, children: [for (var i = 0; i < cols; i++) Expanded(child: one())]),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A small text that is a button: "Hidden: 3 Shorts".
class TextLink extends StatelessWidget {
  const TextLink(this.text, {super.key, required this.onTap});
  final String text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => YfPress(
    onTap: onTap,
    radius: 12,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: YfSize.minTap),
      child: Center(
        widthFactor: 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: YfType.strong.copyWith(color: context.yf.accentText),
          ),
        ),
      ),
    ),
  );
}

/// Videos beside each other when there is room, below each other when not.
class VideoGrid extends StatelessWidget {
  const VideoGrid({super.key, required this.count, required this.builder});
  final int count;
  final Widget Function(BuildContext context, int i) builder;

  /// How many stand beside each other.
  static int columns(double width) => width < 520 ? 1 : (width / 330).ceil().clamp(1, 8);

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, c) {
      final cols = columns(c.crossAxisExtent);
      if (cols == 1) {
        return SliverList.separated(
          itemCount: count,
          itemBuilder: builder,
          separatorBuilder: (_, _) => const SizedBox(height: 22),
        );
      }
      final rows = (count / cols).ceil();
      return SliverList.separated(
        itemCount: rows,
        separatorBuilder: (_, _) => const SizedBox(height: 20),
        itemBuilder: (context, r) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            for (var i = 0; i < cols; i++)
              Expanded(child: r * cols + i < count ? builder(context, r * cols + i) : const SizedBox()),
          ],
        ),
      );
    },
  );
}
