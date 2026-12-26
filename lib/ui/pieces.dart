import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../youtube/models.dart';
import 'app.dart';
import 'bits.dart';
import 'menu.dart';

/// Room for the bar at the bottom and the small player over it.
double bottomRoom(BuildContext context) => context.yfWide ? 110 : 176 + MediaQuery.viewPaddingOf(context).bottom;

/// The colours of a picture, blurred, fading down from the top of a page.
class Backdrop extends StatelessWidget {
  const Backdrop(this.url, {super.key, this.height = 380});
  final String url;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return IgnorePointer(
      child: RepaintBoundary(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: p.isDark ? 0.55 : 0.42),
                Colors.black.withValues(alpha: p.isDark ? 0.3 : 0.2),
                Colors.transparent,
              ],
            ).createShader(r),
            child: ClipRect(
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 46, sigmaY: 46, tileMode: TileMode.mirror),
                // All of it is blurred away, so a small one is enough.
                child: Pic(url, empty: const SizedBox(), width: 80),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What stands on a [Backdrop], which leaves when the page is scrolled.
class BackdropPage extends StatelessWidget {
  const BackdropPage({super.key, required this.url, required this.controller, required this.child});
  final String? url;
  final ScrollController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      if (url != null)
        AnimatedBuilder(
          animation: controller,
          builder: (_, back) {
            final y = controller.hasClients ? controller.offset : 0.0;
            return Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Opacity(opacity: (1 - y / 300).clamp(0, 1), child: back),
            );
          },
          child: Backdrop(url!),
        ),
      SafeArea(bottom: false, child: child),
    ],
  );
}

/// Says when the end of a list comes near. Also when the list is so short that nobody can scroll it, because rules hid the rest.
class NearEnd extends StatefulWidget {
  const NearEnd({super.key, required this.onNear, required this.child});
  final VoidCallback? onNear;
  final Widget child;
  @override
  State<NearEnd> createState() => _NearEndState();
}

class _NearEndState extends State<NearEnd> {
  /// How often it went on without a finger. A list whose every page is hidden must not ask YouTube for ever.
  int _alone = 0;
  ScrollPosition? _place;

  /// After every change of the list. One that is too short to scroll never tells that something changed.
  @override
  void didUpdateWidget(NearEnd old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final p = _place;
      if (mounted && p != null && p.context.notificationContext != null && p.hasContentDimensions) {
        _look(p, finger: false);
      }
    });
  }

  bool _look(ScrollMetrics m, {required bool finger}) {
    if (m.axis != Axis.vertical || m.extentAfter > 900) return false;
    if (finger) {
      _alone = 0;
    } else if (++_alone > 6) {
      return false;
    }
    widget.onNear?.call();
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (n) {
      if (n.depth == 0) _place = Scrollable.maybeOf(n.context)?.position;
      return _look(n.metrics, finger: false);
    },
    child: NotificationListener<ScrollNotification>(
      onNotification: (n) => _look(n.metrics, finger: true),
      child: widget.child,
    ),
  );
}

/// A page of the library: a way back, a name, and what is in it.
class ShelfPage extends StatefulWidget {
  const ShelfPage({
    super.key,
    required this.title,
    required this.slivers,
    this.actions = const [],
    this.onEnd,
    this.glow,
    this.maxWidth = 760,
  });
  final String title;
  final List<Widget> actions;
  final List<Widget> slivers;
  final VoidCallback? onEnd;

  /// A picture whose colours stand behind the top of the page.
  final String? glow;
  final double maxWidth;

  @override
  State<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends State<ShelfPage> {
  final _c = ScrollController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: BackdropPage(
      url: widget.glow,
      controller: _c,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.maxWidth),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
                child: YfTopBar(title: widget.title, actions: widget.actions),
              ),
              Expanded(
                child: NearEnd(
                  onNear: widget.onEnd,
                  child: CustomScrollView(
                    controller: _c,
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(20, 4, 20, bottomRoom(context)),
                        sliver: SliverMainAxisGroup(slivers: widget.slivers),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The top of a list of videos: its first picture, its name, what is in it, and how to play it.
class CoverHead extends StatelessWidget {
  const CoverHead({super.key, required this.title, required this.facts, required this.videos, this.more, this.rest});
  final String title, facts;
  final List<Video> videos;

  /// Everything of it, when only a part is there yet.
  final Future<List<Video>> Function()? rest;

  /// Something else that can be done with all of it.
  final Widget? more;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, first = videos.where((v) => !v.mine).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (first != null) ...[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(YfRadii.card),
                    boxShadow: const [BoxShadow(color: Color(0x40070809), blurRadius: 34, offset: Offset(0, 14))],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(YfRadii.card),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Pic(first.thumbBig, other: first.thumb),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
          Text(title, style: YfType.headline.copyWith(color: p.ink)),
          const SizedBox(height: 4),
          Text(facts, style: YfType.body.copyWith(color: p.inkSoft)),
          if (videos.isNotEmpty) ...[const SizedBox(height: 14), PlayAll(videos, rest: rest)],
          ?more,
        ],
      ),
    );
  }
}

/// The name of a part of a page. With [onTap] it opens all of it.
class Head extends StatelessWidget {
  const Head(this.title, {super.key, this.onTap, this.trailing, this.inset = 0});
  final String title;
  final VoidCallback? onTap;
  final Widget? trailing;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: Row(
        children: [
          Expanded(
            child: YfPress(
              onTap: onTap,
              radius: 12,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: YfSize.minTap),
                child: Row(
                  spacing: 5,
                  children: [
                    Flexible(
                      child: Text(title, style: YfType.title.copyWith(color: p.ink)),
                    ),
                    if (onTap != null) Icon(Ph.caretRight, size: 17, color: p.inkSoft),
                  ],
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Things beside each other that go on over the edge of the screen.
class Rail extends StatelessWidget {
  const Rail({super.key, required this.height, required this.count, required this.builder, this.gap = 12});
  final double height, gap;
  final int count;
  final IndexedWidgetBuilder builder;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.4),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: count,
      separatorBuilder: (_, _) => SizedBox(width: gap),
      itemBuilder: builder,
    ),
  );
}

/// A strip that goes to both edges of the screen, past the margin of the page it stands on.
class ToEdge extends StatelessWidget {
  const ToEdge({super.key, required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.4),
    child: LayoutBuilder(
      builder: (_, c) => OverflowBox(maxWidth: c.maxWidth + 40, child: child),
    ),
  );
}

/// A video in a [Rail].
class RailVideo extends StatelessWidget {
  const RailVideo(this.v, {super.key, this.line, this.width = 172});
  final Video v;
  final String? line;
  final double width;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app;
    return SizedBox(
      width: width,
      child: YfPress(
        onTap: () => app.ctl.open(v),
        onLongPress: () => showVideoMenu(context, v),
        radius: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            VideoThumb(v, radius: 16),
            const SizedBox(height: 7),
            Text(
              app.rules.title(v),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: YfType.strong.copyWith(fontSize: 14, height: 1.28, color: p.ink),
            ),
            const SizedBox(height: 2),
            Text(
              line ?? v.channel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
          ],
        ),
      ),
    );
  }
}

/// The round pictures of channels. A dot says that something new waits there.
class FaceRail extends StatelessWidget {
  const FaceRail(this.channels, {super.key, this.fresh = const {}});
  final List<Channel> channels;
  final Set<String> fresh;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Rail(
      height: 94,
      gap: 14,
      count: channels.length,
      builder: (context, i) {
        final c = channels[i];
        return YfPress(
          onTap: () => openChannel(context, c.id, name: c.name, avatar: c.avatar),
          onLongPress: () => showChannelMenu(context, c),
          radius: 18,
          label: fresh.contains(c.id) ? '${c.name}, something new' : c.name,
          child: SizedBox(
            width: 68,
            child: Column(
              spacing: 6,
              children: [
                Stack(
                  children: [
                    Avatar(name: c.name, url: c.avatar, id: c.id, size: 64),
                    if (fresh.contains(c.id))
                      Positioned(
                        right: 1,
                        bottom: 1,
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: p.accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: p.bg, width: 3),
                          ),
                        ),
                      ),
                  ],
                ),
                Text(
                  c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: YfType.small.copyWith(color: p.inkSoft),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Names with a line under the one that is open.
class TextTabs<T> extends StatelessWidget {
  const TextTabs({super.key, required this.choices, required this.value, required this.onChanged});
  final List<(T, String)> choices;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, n = choices.length;
    final at = choices.indexWhere((c) => c.$1 == value);
    return SizedBox(
      height: 48,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(height: 1, color: p.line),
          ),
          AnimatedAlign(
            duration: context.yfCalm ? Duration.zero : YfMotion.standard,
            curve: YfMotion.curve,
            alignment: Alignment(n < 2 ? 0 : at / (n - 1) * 2 - 1, 1),
            child: FractionallySizedBox(
              widthFactor: 1 / n,
              child: Center(
                heightFactor: 1,
                child: Container(
                  width: 34,
                  height: 3,
                  decoration: BoxDecoration(
                    color: p.accent,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final (v, name) in choices)
                Expanded(
                  child: YfPress(
                    onTap: () => onChanged(v),
                    selected: v == value,
                    radius: 12,
                    child: Center(
                      child: Text(
                        name,
                        maxLines: 1,
                        style: YfType.strong.copyWith(color: v == value ? p.ink : p.inkSoft),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A Short, upright as it is, with its name, how often it was watched, and how far this person got.
class ShortTile extends StatelessWidget {
  const ShortTile(this.v, {super.key, this.onTap});
  final Video v;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final app = context.app, seen = app.lib.seen[v.id], title = app.rules.title(v);
    final done = seen?.done ?? false;
    final facts = [if (v.views != null) views(v.views!), if (v.at != null) ago(v.at!), if (done) 'Watched'].join(', ');
    return YfPress(
      onTap: onTap ?? () => app.ctl.open(v),
      onLongPress: () => showVideoMenu(context, v),
      radius: 16,
      label: [title, if (facts.isNotEmpty) facts].join(', '),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (_, c) => Pic(v.thumbTall, other: v.thumb, width: c.maxWidth),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.2, 0.52, 0.8, 1],
                  colors: [
                    Color(0x80070809),
                    Color(0x00070809),
                    Color(0x00070809),
                    Color(0xA6070809),
                    Color(0xE0070809),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 11,
              right: 9,
              bottom: 11,
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.strong.copyWith(fontSize: 14, height: 1.25, color: Colors.white),
                    ),
                    if (facts.isNotEmpty)
                      Text(
                        facts,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.small.copyWith(color: const Color(0xD9FFFFFF)),
                      ),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: YfIconButton(
                icon: Ph.dotsThree,
                label: 'More for this video',
                iconColor: Colors.white,
                onTap: () => showVideoMenu(context, v),
              ),
            ),
            if (seen != null && (done || seen.part > 0.01))
              Align(
                alignment: Alignment.bottomLeft,
                child: FractionallySizedBox(
                  widthFactor: (done ? 1.0 : seen.part).clamp(0.02, 1),
                  child: Container(height: 4, color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Swipe it to the left, and it goes.
class SwipeAway extends StatelessWidget {
  const SwipeAway({super.key, required this.id, required this.onGone, required this.child, this.label = 'Remove'});
  final String id, label;
  final VoidCallback onGone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Dismissible(
      key: ValueKey(id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onGone(),
      background: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 18),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Text(label, style: YfType.strong.copyWith(color: p.inkSoft)),
              Icon(Ph.trash, size: 20, color: p.inkSoft),
            ],
          ),
        ),
      ),
      child: ColoredBox(color: p.bg, child: child),
    );
  }
}

/// Play all of it, or mixed.
class PlayAll extends StatelessWidget {
  const PlayAll(this.videos, {super.key, this.rest});
  final List<Video> videos;
  final Future<List<Video>> Function()? rest;

  Future<void> _play(BuildContext context, {bool mixed = false}) async {
    final app = context.app, rest = this.rest;
    // Mixed means all of them, so all have to be there first.
    if (mixed && rest != null) app.ctl.say('Looking at all of it.');
    final l = [...mixed && rest != null ? await rest() : videos];
    if (mixed) l.shuffle();
    app.lib.queue
      ..clear()
      ..addAll(l.skip(1));
    app.lib.save();
    unawaited(app.ctl.open(l.first));
    if (mixed || rest == null) return;
    final all = await rest(), have = {for (final v in l) v.id};
    // Somebody may have gone on to something else by now.
    if (!l.any((v) => v.id == app.ctl.video?.id)) return;
    app.lib.queue.addAll(all.where((v) => have.add(v.id)));
    app.lib.save();
  }

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Expanded(
        child: YfPrimaryButton(label: 'Play all', icon: PhFill.play, onTap: () => _play(context)),
      ),
      YfIconButton(
        icon: Ph.shuffle,
        label: 'Play mixed',
        filled: true,
        size: YfSize.primary,
        color: context.yf.isDark ? context.yf.raised : context.yf.surface,
        iconColor: context.yf.ink,
        onTap: () => _play(context, mixed: true),
      ),
    ],
  );
}

/// A page of the bottom bar that goes back to its top when its icon is tapped again. At the top already, it does [onTop].
class ToTop extends StatefulWidget {
  const ToTop({super.key, required this.tab, required this.builder, this.onTop});
  final int tab;
  final VoidCallback? onTop;
  final Widget Function(ScrollController c) builder;
  @override
  State<ToTop> createState() => _ToTopState();
}

class _ToTopState extends State<ToTop> {
  final _c = ScrollController();
  late final ValueNotifier<int> _again = context.app.again;

  @override
  void initState() {
    super.initState();
    _again.addListener(_go);
  }

  void _go() {
    if (!mounted || context.app.tab.value != widget.tab || !_c.hasClients) return;
    if (_c.offset > 4) {
      _c.animateTo(0, duration: const Duration(milliseconds: 420), curve: YfMotion.curve);
    } else {
      widget.onTop?.call();
    }
  }

  @override
  void dispose() {
    _again.removeListener(_go);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_c);
}
