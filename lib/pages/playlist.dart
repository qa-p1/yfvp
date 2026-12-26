import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../data/library.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/menu.dart';
import '../ui/pieces.dart';
import '../ui/sheets.dart';
import '../youtube/models.dart';

class ListCard extends StatelessWidget {
  const ListCard(this.l, {super.key, this.inChannel = false});
  final ListInfo l;
  final bool inChannel;
  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfPress(
      onTap: () => openPage(context, PlaylistPage.youtube(l.id, l.title)),
      radius: 14,
      child: Row(
        spacing: 12,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 148,
              height: 83,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Pic(l.picture == null ? null : 'https://i.ytimg.com/vi/${l.picture}/mqdefault.jpg'),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      width: 50,
                      color: const Color(0xB30B0C0D),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 2,
                        children: [
                          const Icon(Ph.playlist, size: 20, color: Colors.white),
                          if (l.count != null)
                            Text('${l.count}', style: YfType.numberSmall.copyWith(color: Colors.white)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(
                  l.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.strong.copyWith(color: p.ink),
                ),
                Text(
                  [
                    if (l.channel.isNotEmpty && !inChannel) l.channel,
                    if (l.count != null) many(l.count!, 'video'),
                  ].join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.caption.copyWith(color: p.inkSoft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A playlist, the person's own or one on YouTube.
class PlaylistPage extends StatefulWidget {
  const PlaylistPage.mine(this.mine, {super.key}) : id = null, title = null;
  const PlaylistPage.youtube(this.id, this.title, {super.key}) : mine = null;
  final Playlist? mine;
  final String? id, title;
  @override
  State<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<PlaylistPage> {
  final _videos = <Video>[];
  String? _next;
  String? _title;
  bool _busy = false;
  Failure? _failure;

  @override
  void initState() {
    super.initState();
    if (widget.id != null) WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    final yt = context.app.yt;
    try {
      if (_next == null) {
        final r = await yt.list(widget.id!);
        _title = r.title;
        _videos.addAll(r.page.videos);
        _next = r.page.next;
      } else {
        final p = await yt.more(_next!);
        _videos.addAll(p.videos);
        _next = p.videos.isEmpty ? null : p.next;
      }
    } on Failure catch (e) {
      _failure = e;
    } on Object catch (e) {
      _failure = Failure('This playlist does not want to load.', why: '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  /// All of it. YouTube gives a long one in parts, and here each of them is wanted.
  Future<List<Video>> _all() async {
    for (var i = 0; i < 60 && _next != null && mounted; i++) {
      while (_busy && mounted) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      if (_next == null || !mounted) break;
      await _load();
      if (_failure != null) break;
    }
    return [..._videos];
  }

  bool _keeping = false;

  Future<void> _keep() async {
    if (_keeping) return;
    setState(() => _keeping = true);
    final app = context.app, lib = app.lib, id = 'y${widget.id}';
    if (_next != null) app.ctl.say('Taking all of it.');
    final all = await _all(), part = _next != null;
    final old = lib.lists.where((l) => l.id == id).firstOrNull;
    if (old == null) {
      lib.lists.insert(0, Playlist(id, _title ?? 'Playlist', all));
    } else {
      final have = {for (final v in old.videos) v.id};
      old.videos.addAll(all.where((v) => have.add(v.id)));
    }
    lib.save();
    app.ctl.say(
      part
          ? 'Only the first ${all.length} came. Try it again later for the rest.'
          : old == null
          ? 'It is in your library now.'
          : 'Your library has all of it.',
    );
    if (mounted) setState(() => _keeping = false);
  }

  void _rename(Playlist l) => openSheet<void>(
    context,
    builder: (sheet) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text('Another name', style: YfType.heading.copyWith(color: sheet.yf.ink)),
        NewList(
          focus: true,
          old: l.name,
          onNamed: (n) {
            l.name = n;
            context.app.lib.save();
            Navigator.pop(sheet);
          },
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, lib = app.lib, mine = widget.mine;
    return ListenableBuilder(
      listenable: lib,
      builder: (context, _) {
        final v = mine?.videos ?? _videos;
        final secs = v.fold(0, (a, x) => a + (x.seconds ?? 0));
        return ShelfPage(
          title: '',
          glow: v.firstOrNull?.thumb,
          onEnd: () => _next != null && !_busy && _failure == null ? _load() : null,
          actions: [
            if (mine != null) YfIconButton(icon: Ph.pencilSimple, label: 'Another name', onTap: () => _rename(mine)),
            if (mine != null)
              YfIconButton(
                icon: Ph.trash,
                label: 'Delete this playlist',
                onTap: () async {
                  if (!await ask(
                    context,
                    title: 'Delete “${mine.name}”?',
                    text: 'The videos themselves stay where they are.',
                    yes: 'Delete',
                  ))
                    return;
                  lib.lists.remove(mine);
                  lib.save();
                  if (context.mounted) Navigator.pop(context);
                },
              )
            else if (v.isNotEmpty)
              YfIconButton(
                icon: lib.lists.any((l) => l.id == 'y${widget.id}') ? Ph.check : Ph.plus,
                label: 'Keep it in my library',
                onTap: _keep,
              ),
          ],
          slivers: [
            SliverToBoxAdapter(
              child: CoverHead(
                title: mine?.name ?? _title ?? widget.title ?? '',
                facts: v.isEmpty
                    ? (mine == null ? '' : 'Empty')
                    : '${v.length}${_next != null ? ' and more' : ''} ${v.length == 1 ? 'video' : 'videos'}${secs > 0 ? ', ${longTime(secs)}' : ''}',
                videos: v,
                rest: _next == null ? null : _all,
              ),
            ),
            if (mine != null)
              SliverReorderableList(
                itemCount: v.length,
                onReorderItem: (a, b) {
                  v.insert(b, v.removeAt(a));
                  lib.save();
                },
                itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                  key: ValueKey(v[i].id),
                  index: i,
                  child: Material(
                    color: p.bg,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: SwipeAway(
                        id: v[i].id,
                        label: 'Take out',
                        onGone: () {
                          final gone = v[i];
                          lib.inList(mine, gone, false);
                          app.ctl.say(
                            'Taken out.',
                            action: 'Undo',
                            run: () {
                              mine.videos.insert(i.clamp(0, mine.videos.length), gone);
                              lib.save();
                            },
                          );
                        },
                        child: VideoRow(v[i]),
                      ),
                    ),
                  ),
                ),
              )
            else
              SliverList.separated(
                itemCount: v.length,
                itemBuilder: (_, i) => VideoRow(v[i]),
                separatorBuilder: (_, _) => const SizedBox(height: 14),
              ),
            SliverToBoxAdapter(
              child: _failure != null
                  ? TroubleCard(_failure!, again: _load)
                  : _busy
                  ? v.isEmpty
                        ? const Holes(rows: true, count: 5)
                        : const Waiting()
                  : v.isEmpty
                  ? const YfEmpty(
                      icon: Ph.playlist,
                      title: 'Nothing in here yet.',
                      detail: 'Hold any video and choose “Put in a playlist”.',
                    )
                  : const SizedBox(),
            ),
          ],
        );
      },
    );
  }
}
