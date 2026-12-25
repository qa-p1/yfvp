import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../youtube/models.dart';
import 'app.dart';
import 'brand.dart';
import 'menu.dart';
import 'web_image.dart';

class Pic extends StatelessWidget {
  const Pic(this.url, {super.key, this.other, this.fit = BoxFit.cover, this.empty});
  final String? url;
  final String? other;
  final BoxFit fit;
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    final hole = empty ?? ColoredBox(color: context.yf.line);
    if (url == null) return hole;
    return Image(
      image: WebImage(context.app.pictures, url!, other: other),
      fit: fit,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      frameBuilder: (_, child, frame, now) => frame == null && !now ? hole : child,
      errorBuilder: (_, _, _) => hole,
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.url, this.id, this.size = 40});
  final String name;
  final String? url;

  /// Of the channel. With it the picture is found when the list did not bring one.
  final String? id;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final letter = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final face = url;
    if (face == null && id != null && id!.isNotEmpty) {
      final faces = context.app.faces;
      return ListenableBuilder(
        listenable: faces,
        builder: (_, _) => Avatar(name: name, url: faces.of(id!), size: size),
      );
    }
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: Pic(
          url,
          empty: ColoredBox(
            color: p.accentSoft,
            child: Center(
              child: Text(
                letter,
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
    '${count(v.views!)} views',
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
              GestureDetector(
                onTap: v.channelId == null
                    ? null
                    : () => openChannel(context, v.channelId!, name: v.channel, avatar: v.avatar),
                child: Padding(
                  padding: const EdgeInsets.only(right: 10, top: 1),
                  child: Avatar(name: v.channel, url: v.avatar, id: v.channelId, size: 38),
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

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, c) {
      final n = (c.crossAxisExtent / 330).ceil().clamp(1, 8);
      final cols = c.crossAxisExtent < 520 ? 1 : n;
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
