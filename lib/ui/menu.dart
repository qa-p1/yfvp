import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../pages/channel.dart';
import '../pages/filters.dart' show NewGroup;
import '../youtube/models.dart';
import 'app.dart';
import 'bits.dart';
import 'download.dart';
import 'sheets.dart';

/// The channel of a video. The page opens at once, also when the list did not say which channel it is.
void openChannelOf(BuildContext context, Video v) {
  final faces = context.app.faces;
  openChannel(context, faces.owner(v) ?? '', name: v.channel, avatar: faces.face(v), of: v);
}

void openChannel(BuildContext context, String id, {String? name, String? avatar, Video? of}) {
  final app = context.app;
  app.ctl.show(false);
  app.nav.currentState?.push(
    MaterialPageRoute<void>(
      builder: (_) => ChannelPage(id: id, name: name, avatar: avatar, of: of),
    ),
  );
}

void openPage(BuildContext context, Widget page) => openPageOf(context.app, page);

void openPageOf(App app, Widget page) {
  app.ctl.show(false);
  app.nav.currentState?.push(MaterialPageRoute<void>(builder: (_) => page));
}

Future<void> shareVideo(BuildContext context, Video v, {double at = 0}) async {
  final box = context.findRenderObject() as RenderBox?;
  await SharePlus.instance.share(
    ShareParams(
      text: '${v.title}\n${v.link(at)}',
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}

/// Everything that can be done with a video, from any list.
Future<void> showVideoMenu(BuildContext from, Video v) {
  // The list below may be new by the time something is chosen, and then the row it came from is gone. The page is not.
  final context = Navigator.of(from).context;
  final app = context.app, lib = app.lib;
  return openSheet<void>(
    context,
    builder: (sheet) {
      final p = sheet.yf;
      void go(void Function() f, [String? said]) {
        Navigator.pop(sheet);
        f();
        if (said != null) app.ctl.say(said);
      }

      final saved = lib.saved[v.id]?.done ?? false;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 12,
            children: [
              SizedBox(width: 104, child: VideoThumb(v, radius: 14)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      app.rules.title(v),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.strong.copyWith(color: p.ink),
                    ),
                    if (v.channel.isNotEmpty) Text(v.channel, style: YfType.caption.copyWith(color: p.inkSoft)),
                  ],
                ),
              ),
            ],
          ),
          YfCard.rows([
            YfRow(icon: Ph.queue, title: 'Play next', onTap: () => go(() => lib.playNext(v), 'Plays next.')),
            YfRow(
              icon: Ph.plus,
              title: 'Add to the queue',
              onTap: () => go(() => lib.playLast(v), '${lib.queue.length + 1} in the queue.'),
            ),
            YfRow(
              icon: Ph.squaresFour,
              title: 'Open for later',
              detail: 'As a tab',
              onTap: () => go(() => lib.openTab(v), 'Waits under Open.'),
            ),
            YfRow(
              icon: Ph.clock,
              title: lib.isLater(v.id) ? 'Remove from watch later' : 'Watch later',
              onTap: () => go(() => lib.setLater(v, !lib.isLater(v.id))),
            ),
            YfRow(icon: Ph.playlist, title: 'Put in a playlist', onTap: () => go(() => showPlaylists(context, v))),
            if (!v.mine)
              YfRow(
                icon: Ph.downloadSimple,
                title: saved ? 'Downloaded' : 'Download',
                detail: saved
                    ? '${savedAs(lib.saved[v.id]!)}, ${size(lib.saved[v.id]!.bytes)}'
                    : 'Choose the quality, or only sound',
                onTap: () => go(() => showDownload(context, v)),
              ),
            if (!v.mine) YfRow(icon: Ph.shareNetwork, title: 'Share', onTap: () => go(() => shareVideo(context, v))),
          ]),
          if (!v.mine && v.channel.isNotEmpty)
            YfCard.rows([
              YfRow(
                icon: Ph.user,
                title: v.channel,
                detail: 'Everything from this channel',
                onTap: () => go(() => openChannelOf(context, v)),
              ),
              YfRow(icon: Ph.eyeSlash, title: 'Never show this channel', onTap: () => go(() => hideChannelOf(app, v))),
            ]),
        ],
      );
    },
  );
}

/// Never again anything from the channel of this video.
Future<void> hideChannelOf(App app, Video v) async {
  try {
    final c = await app.faces.find(v);
    app.lib.block(c, true);
    app.ctl.say('${c.name} is gone.', action: 'Undo', run: () => app.lib.block(c, false));
  } on Failure catch (e) {
    app.ctl.say(e.say);
  }
}

Future<void> showPlaylists(BuildContext context, Video v) {
  final lib = context.app.lib;
  return openSheet<void>(
    context,
    builder: (sheet) => ListenableBuilder(
      listenable: lib,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text('Put it in', style: YfType.heading.copyWith(color: context.yf.ink)),
          if (lib.lists.isNotEmpty)
            YfCard.rows([
              for (final l in lib.lists)
                YfSwitchRow(
                  icon: Ph.playlist,
                  title: l.name,
                  detail: many(l.videos.length, 'video'),
                  value: l.videos.any((x) => x.id == v.id),
                  onChanged: (on) => lib.inList(l, v, on),
                ),
            ]),
          NewList(onNamed: (n) => lib.inList(lib.addList(n), v, true)),
        ],
      ),
    ),
  );
}

class NewList extends StatefulWidget {
  const NewList({super.key, required this.onNamed, this.focus = false, this.old = ''});
  final bool focus;

  /// The name it has, when it gets another one.
  final String old;
  final ValueChanged<String> onNamed;
  @override
  State<NewList> createState() => _NewListState();
}

class _NewListState extends State<NewList> {
  late final _c = TextEditingController(text: widget.old);

  void _go() {
    final n = _c.text.trim();
    if (n.isEmpty) return;
    _c.clear();
    widget.onNamed(n);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => YfField(
    controller: _c,
    autofocus: widget.focus,
    hint: 'Name of a new playlist',
    icon: widget.old.isEmpty ? Ph.plus : Ph.pencilSimple,
    onPage: true,
    onSubmitted: (_) => _go(),
    trailing: YfIconButton(icon: Ph.check, label: widget.old.isEmpty ? 'Make it' : 'Keep the name', onTap: _go),
  );
}

/// Everything that can be done with a channel.
Future<void> showChannelMenu(BuildContext context, Channel c) {
  final app = context.app, lib = app.lib;
  return openSheet<void>(
    context,
    builder: (sheet) {
      final p = sheet.yf, on = lib.isFollowing(c.id), hidden = lib.blocked.any((x) => x.id == c.id);
      void go(void Function() f) {
        Navigator.pop(sheet);
        f();
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 12,
            children: [
              Avatar(name: c.name, url: c.avatar, id: c.id, size: 48),
              Expanded(
                child: Text(c.name, style: YfType.heading.copyWith(color: p.ink)),
              ),
            ],
          ),
          YfCard.rows([
            YfRow(
              icon: on ? Ph.userMinus : Ph.userPlus,
              title: on ? 'Stop following' : 'Follow',
              onTap: () => go(() {
                followChannel(app, c, !on);
                if (on)
                  app.ctl.say(
                    'You no longer follow ${c.name}.',
                    action: 'Undo',
                    run: () => followChannel(app, c, true),
                  );
              }),
            ),
            if (on)
              YfRow(
                icon: Ph.folderPlus,
                title: 'Groups',
                detail: lib.groups.where((g) => g.channels.contains(c.id)).map((g) => g.name).join(', '),
                onTap: () => go(() => showGroups(context, c.id)),
              ),
            YfRow(
              icon: Ph.shareNetwork,
              title: 'Share',
              onTap: () => go(
                () => SharePlus.instance.share(ShareParams(text: '${c.name}\nhttps://www.youtube.com/channel/${c.id}')),
              ),
            ),
            YfRow(
              icon: hidden ? Ph.eye : Ph.eyeSlash,
              title: hidden ? 'Show this channel again' : 'Never show this channel',
              onTap: () => go(() {
                lib.block(c, !hidden);
                if (!hidden) app.ctl.say('${c.name} is gone.', action: 'Undo', run: () => lib.block(c, false));
              }),
            ),
          ]),
        ],
      );
    },
  );
}

/// Here, and on YouTube too when the person wants that.
void followChannel(App app, Channel c, bool on) {
  app.lib.follow(c, on);
  if (!app.account.signedIn || !app.lib.settings.actAsMe) return;
  unawaited(app.account.follow(c.id, on).catchError((Object e) => app.ctl.say('YouTube was not told: $e')));
}

/// Which of the person's groups this channel is in.
Future<void> showGroups(BuildContext context, String id) {
  final lib = context.app.lib;
  return openSheet<void>(
    context,
    builder: (sheet) => ListenableBuilder(
      listenable: lib,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text('Groups', style: YfType.heading.copyWith(color: context.yf.ink)),
          Text('They stand as buttons over your channels.', style: YfType.body.copyWith(color: context.yf.inkSoft)),
          if (lib.groups.isNotEmpty)
            YfCard.rows([
              for (final g in lib.groups)
                YfSwitchRow(
                  icon: Ph.folder,
                  title: g.name,
                  detail: many(g.channels.length, 'channel'),
                  value: g.channels.contains(id),
                  onChanged: (on) {
                    on ? g.channels.add(id) : g.channels.remove(id);
                    if (g.channels.isEmpty) lib.groups.remove(g);
                    lib.save();
                  },
                ),
            ]),
          NewGroup(id),
        ],
      ),
    ),
  );
}
