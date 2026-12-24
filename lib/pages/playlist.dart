import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../data/library.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/menu.dart';
import '../ui/sheets.dart';
import '../youtube/models.dart';

/// Room for the bar at the bottom and the small player over it.
double bottomRoom(BuildContext context) => context.yfWide ? 110 : 176 + MediaQuery.viewPaddingOf(context).bottom;

class ListCard extends StatelessWidget {
  const ListCard(this.l, {super.key});
  final ListInfo l;
  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfCard(
      onTap: () => openPage(context, PlaylistPage.youtube(l.id, l.title)),
      padding: const EdgeInsets.all(12),
      child: Row(
        spacing: 12,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 112,
              height: 63,
              child: Pic(l.picture == null ? null : 'https://i.ytimg.com/vi/${l.picture}/mqdefault.jpg'),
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
                  [if (l.channel.isNotEmpty) l.channel, if (l.count != null) '${l.count} videos'].join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.caption.copyWith(color: p.inkSoft),
                ),
              ],
            ),
          ),
          Icon(Ph.caretRight, size: 17, color: p.inkFaint),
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

  void _play(List<Video> v, {bool mixed = false}) {
    if (v.isEmpty) return;
    final app = context.app, l = [...v];
    if (mixed) l.shuffle();
    app.lib.queue
      ..clear()
      ..addAll(l.skip(1));
    app.lib.save();
    app.ctl.open(l.first);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf, app = context.app, lib = app.lib, mine = widget.mine;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: lib,
          builder: (context, _) {
            final v = mine?.videos ?? _videos;
            final secs = v.fold(0, (a, x) => a + (x.seconds ?? 0));
            return NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.extentAfter < 900 && _next != null && !_busy && _failure == null) _load();
                return false;
              },
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(20, 6, 20, bottomRoom(context)),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 12,
                                children: [
                                  YfTopBar(
                                    title: '',
                                    actions: [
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
                                        ),
                                    ],
                                  ),
                                  Text(
                                    mine?.name ?? _title ?? widget.title ?? '',
                                    style: YfType.headline.copyWith(color: p.ink),
                                  ),
                                  Text(
                                    '${v.length}${_next != null ? ' and more' : ''} videos${secs > 0 ? ', ${longTime(secs)}' : ''}',
                                    style: YfType.caption.copyWith(color: p.inkSoft),
                                  ),
                                  if (v.isNotEmpty)
                                    Row(
                                      spacing: 8,
                                      children: [
                                        Expanded(
                                          child: YfPrimaryButton(
                                            label: 'Play',
                                            icon: PhFill.play,
                                            onTap: () => _play(v),
                                          ),
                                        ),
                                        YfQuietButton(
                                          label: 'Mixed',
                                          icon: Ph.shuffle,
                                          expand: false,
                                          onPage: true,
                                          onTap: () => _play(v, mixed: true),
                                        ),
                                      ],
                                    ),
                                  if (mine == null && v.isNotEmpty)
                                    TextLink(
                                      'Keep it in my library',
                                      onTap: () {
                                        lib.lists.insert(0, Playlist('y${widget.id}', _title ?? 'Playlist', [...v]));
                                        lib.save();
                                        app.ctl.say('It is under Library, Playlists.');
                                      },
                                    ),
                                  const SizedBox(),
                                ],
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
                                      padding: const EdgeInsets.symmetric(vertical: 6),
                                      child: VideoRow(
                                        v[i],
                                        trailing: YfIconButton(
                                          icon: Ph.x,
                                          label: 'Take out',
                                          onTap: () => lib.inList(mine, v[i], false),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              SliverList.separated(
                                itemCount: v.length,
                                itemBuilder: (_, i) => VideoRow(v[i]),
                                separatorBuilder: (_, _) => const SizedBox(height: 12),
                              ),
                            SliverToBoxAdapter(
                              child: _failure != null
                                  ? TroubleCard(_failure!, again: _load)
                                  : _busy
                                  ? const Waiting()
                                  : v.isEmpty
                                  ? const YfEmpty(
                                      icon: Ph.playlist,
                                      title: 'Nothing in here yet.',
                                      detail: 'Hold any video and choose “Put in a playlist”.',
                                    )
                                  : const SizedBox(),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
