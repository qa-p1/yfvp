import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/say.dart';
import '../pages/channel.dart';
import '../youtube/models.dart';
import 'app.dart';
import 'bits.dart';
import 'sheets.dart';

void openChannel(BuildContext context, String id, {String? name, String? avatar}) {
  final app = context.app;
  app.ctl.show(false);
  app.nav.currentState?.push(
    MaterialPageRoute<void>(
      builder: (_) => ChannelPage(id: id, name: name, avatar: avatar),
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
Future<void> showVideoMenu(BuildContext context, Video v) {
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

      final channel = Channel(id: v.channelId ?? '', name: v.channel, avatar: v.avatar);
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
                title: saved ? 'Delete from this device' : 'Save on this device',
                detail: saved ? size(lib.saved[v.id]!.bytes) : 'Plays without internet',
                onTap: () => go(
                  () => saved ? app.saver.remove(v.id) : app.saver.save(v, lib.settings.quality),
                  saved ? null : 'Saving. You find it in your library.',
                ),
              ),
            if (!v.mine) YfRow(icon: Ph.shareNetwork, title: 'Share', onTap: () => go(() => shareVideo(context, v))),
          ]),
          if (v.channelId != null)
            YfCard.rows([
              YfRow(
                icon: Ph.user,
                title: v.channel,
                detail: 'Everything from this channel',
                onTap: () => go(() => openChannel(context, v.channelId!, name: v.channel, avatar: v.avatar)),
              ),
              YfRow(
                icon: Ph.eyeSlash,
                title: 'Never show this channel',
                onTap: () {
                  Navigator.pop(sheet);
                  lib.block(channel, true);
                  app.ctl.say('${v.channel} is gone.', action: 'Undo', run: () => lib.block(channel, false));
                },
              ),
            ]),
        ],
      );
    },
  );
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
                  detail: '${l.videos.length} videos',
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
  const NewList({super.key, required this.onNamed});
  final ValueChanged<String> onNamed;
  @override
  State<NewList> createState() => _NewListState();
}

class _NewListState extends State<NewList> {
  final _c = TextEditingController();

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
    hint: 'Name of a new playlist',
    icon: Ph.plus,
    onPage: true,
    onSubmitted: (_) => _go(),
    trailing: YfIconButton(icon: Ph.check, label: 'Make it', onTap: _go),
  );
}
