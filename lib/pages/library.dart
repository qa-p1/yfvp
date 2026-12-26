import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../ui/app.dart';
import '../data/files.dart';
import '../data/library.dart';
import '../ui/bits.dart';
import '../ui/download.dart';
import '../ui/menu.dart';
import '../ui/pieces.dart';
import '../ui/sheets.dart';
import 'channels.dart';
import 'history.dart';
import 'playlist.dart';

/// Videos that wait, like tabs in a browser.
class TabsPage extends StatelessWidget {
  const TabsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib, c = context.yf;
    return ListenableBuilder(
      listenable: Listenable.merge([lib, app.ctl]),
      builder: (context, _) => SafeArea(
        bottom: false,
        child: ToTop(
          tab: 2,
          builder: (top) => CustomScrollView(
            controller: top,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(20, 14, 20, bottomRoom(context)),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 6,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text('Open videos', style: YfType.headline.copyWith(color: c.ink)),
                                ),
                                if (lib.open.isNotEmpty)
                                  TextLink(
                                    'Close all',
                                    onTap: () {
                                      final old = [...lib.open];
                                      lib.open.clear();
                                      lib.save();
                                      app.ctl.say(
                                        '${old.length} closed.',
                                        action: 'Undo',
                                        run: () {
                                          lib.open.addAll(old);
                                          lib.save();
                                        },
                                      );
                                    },
                                  ),
                              ],
                            ),
                            Text(
                              'Like in a browser. Each one stays where you stopped.',
                              style: YfType.caption.copyWith(color: c.inkSoft),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (lib.open.isEmpty)
                      const SliverToBoxAdapter(
                        child: YfEmpty(
                          icon: Ph.squaresFour,
                          title: 'No open videos.',
                          detail: 'Everything you start waits here until you close it. Hold any video to put it here for later.',
                        ),
                      ),
                    SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 260,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 14,
                        childAspectRatio: 1.17,
                      ),
                      itemCount: lib.open.length,
                      itemBuilder: (context, i) {
                        final v = lib.open[lib.open.length - 1 - i];
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 7,
                          children: [
                            Stack(
                              children: [
                                YfPress(
                                  onTap: () => app.ctl.open(v),
                                  onLongPress: () => showVideoMenu(context, v),
                                  radius: 18,
                                  label: 'Play ${app.rules.title(v)}',
                                  child: VideoThumb(v, radius: 18),
                                ),
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: YfPress(
                                    onTap: () {
                                      final at = lib.open.indexOf(v);
                                      lib.closeTab(v.id);
                                      app.ctl.say('Closed.', action: 'Undo', run: () => lib.putBack(lib.open, at, v));
                                    },
                                    label: 'Close',
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(10, 6, 6, 10),
                                      child: Container(
                                        width: 28,
                                        height: 28,
                                        decoration: const BoxDecoration(
                                          color: Color(0xCC0B0C0D),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Ph.x, size: 15, color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Expanded(
                              child: Text(
                                app.rules.title(v),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: YfType.strong.copyWith(
                                  fontSize: 14,
                                  color: v.id == app.ctl.video?.id ? c.accentText : c.ink,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Everything that is the person's own. What was watched and who is followed come first.
class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib, p = context.yf;
    return ListenableBuilder(
      listenable: Listenable.merge([lib, app.saver, app.feeds]),
      builder: (context, _) {
        final seen = lib.history.take(14).toList(), now = channelsNow(context);
        final done = lib.saved.values.where((s) => s.done).length, going = app.saver.part;
        final secs = lib.later.fold(0, (a, v) => a + (v.seconds ?? 0));
        Widget quiet(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(t, style: YfType.body.copyWith(color: p.inkSoft)),
        );
        return SafeArea(
          bottom: false,
          child: ToTop(
            tab: 3,
            builder: (c) => ListView(
              controller: c,
              padding: EdgeInsets.only(top: 14, bottom: bottomRoom(context)),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Text('Library', style: YfType.headline.copyWith(color: p.ink)),
                ),
                Head('History', inset: 20, onTap: () => openPage(context, const HistoryPage())),
                if (seen.isEmpty)
                  quiet('What you watch shows up here.')
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Rail(height: 166, count: seen.length, builder: (_, i) => RailVideo(seen[i].video)),
                  ),
                const SizedBox(height: 14),
                Head('Channels', inset: 20, onTap: () => openPage(context, const ChannelsPage())),
                if (lib.follows.isEmpty)
                  quiet('Channels you follow show up here.')
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: FaceRail(now.order.take(24).toList(), fresh: now.fresh),
                  ),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: YfCard.rows([
                        YfRow(
                          icon: Ph.clock,
                          title: 'Watch later',
                          detail: lib.later.isEmpty
                              ? 'Nothing waits'
                              : '${_videos(lib.later.length)}${secs > 0 ? ', ${longTime(secs)}' : ''}',
                          onTap: () => openPage(context, const LaterPage()),
                        ),
                        YfRow(
                          icon: Ph.downloadSimple,
                          title: 'Downloads',
                          detail: going.isNotEmpty
                              ? 'Downloading, ${(going.values.reduce((a, b) => a + b) / going.length * 100).round()}%'
                              : app.saver.trouble.isNotEmpty
                              ? 'One of them stopped'
                              : done == 0
                              ? 'For when there is no internet'
                              : '${_videos(done)}, ${size(app.saver.bytes)}',
                          onTap: () => openPage(context, const DownloadsPage()),
                        ),
                        YfRow(
                          icon: Ph.folder,
                          title: 'My files',
                          detail: 'Videos that are already yours',
                          onTap: () => openPage(context, const FilesPage()),
                        ),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Head(
                  'Playlists',
                  inset: 20,
                  trailing: YfIconButton(
                    icon: Ph.plus,
                    label: 'New playlist',
                    onTap: () => openSheet<void>(
                      context,
                      builder: (sheet) => Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          Text('New playlist', style: YfType.heading.copyWith(color: sheet.yf.ink)),
                          NewList(
                            focus: true,
                            onNamed: (n) {
                              lib.addList(n);
                              Navigator.pop(sheet);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (lib.lists.isEmpty)
                  quiet('Make one with the plus.')
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Rail(height: 158, count: lib.lists.length, builder: (_, i) => _ListTile(lib.lists[i])),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _videos(int n) => '$n ${n == 1 ? 'video' : 'videos'}';

/// A playlist with its first picture, and the edges of two more behind it.
class _ListTile extends StatelessWidget {
  const _ListTile(this.l);
  final Playlist l;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    Widget edge(double inset, double alpha) => Container(
      height: 5,
      margin: EdgeInsets.symmetric(horizontal: inset),
      decoration: BoxDecoration(
        color: p.inkFaint.withValues(alpha: alpha),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
      ),
    );
    return SizedBox(
      width: 172,
      child: YfPress(
        onTap: () => openPage(context, PlaylistPage.mine(l)),
        radius: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            edge(24, 0.35),
            const SizedBox(height: 2),
            edge(12, 0.6),
            const SizedBox(height: 2),
            if (l.videos.isEmpty)
              AspectRatio(
                aspectRatio: 16 / 9,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(16)),
                  child: Icon(Ph.playlist, color: p.inkSoft),
                ),
              )
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(aspectRatio: 16 / 9, child: Pic(l.videos.first.thumb)),
              ),
            const SizedBox(height: 7),
            Text(
              l.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: YfType.strong.copyWith(fontSize: 14, color: p.ink),
            ),
            Text(_videos(l.videos.length), style: YfType.caption.copyWith(color: p.inkSoft)),
          ],
        ),
      ),
    );
  }
}

class LaterPage extends StatelessWidget {
  const LaterPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib;
    return ListenableBuilder(
      listenable: lib,
      builder: (context, _) {
        final l = lib.later, secs = l.fold(0, (a, v) => a + (v.seconds ?? 0));
        return ShelfPage(
          title: '',
          glow: l.firstOrNull?.thumb,
          slivers: [
            SliverToBoxAdapter(
              child: CoverHead(
                title: 'Watch later',
                facts: l.isEmpty
                    ? 'Nothing waits here'
                    : '${_videos(l.length)}${secs > 0 ? ', ${longTime(secs)}' : ''}',
                videos: l,
                more: !l.any(lib.seenAll)
                    ? null
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: Transform.translate(
                          offset: const Offset(-8, 6),
                          child: TextLink(
                            'Take out what is finished',
                            onTap: () {
                              final old = [...l], n = l.where(lib.seenAll).length;
                              l.removeWhere(lib.seenAll);
                              lib.save();
                              app.ctl.say(
                                '${_videos(n)} taken out.',
                                action: 'Undo',
                                run: () {
                                  final new_ = l.where((v) => !old.any((x) => x.id == v.id)).toList();
                                  l
                                    ..clear()
                                    ..addAll([...new_, ...old]);
                                  lib.save();
                                },
                              );
                            },
                          ),
                        ),
                      ),
              ),
            ),
            if (l.isEmpty)
              const SliverToBoxAdapter(
                child: YfEmpty(
                  icon: Ph.clock,
                  title: 'For when there is time.',
                  detail: 'Tap “Later” under a video, or hold it in any list.',
                ),
              )
            else ...[
              SliverList.separated(
                itemCount: l.length,
                separatorBuilder: (_, _) => const SizedBox(height: 14),
                itemBuilder: (_, i) {
                  final v = l[i];
                  return SwipeAway(
                    id: v.id,
                    label: 'Take out',
                    onGone: () {
                      lib.setLater(v, false);
                      app.ctl.say('Taken out.', action: 'Undo', run: () => lib.putBack(l, i, v));
                    },
                    child: VideoRow(v),
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }
}

class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib, s = app.saver, p = context.yf;
    return ListenableBuilder(
      listenable: Listenable.merge([lib, s]),
      builder: (context, _) {
        final all = lib.saved.values.where((x) => !s.leaving.contains(x.video.id)).toList()
          ..sort((a, b) => b.at.compareTo(a.at));
        final done = all.where((x) => x.done).toList(), open = all.where((x) => !x.done).toList();
        return ShelfPage(
          title: '',
          glow: done.firstOrNull?.video.thumb,
          slivers: [
            SliverToBoxAdapter(
              child: CoverHead(
                title: 'Downloads',
                facts: done.isEmpty
                    ? 'They play without internet'
                    : '${_videos(done.length)}, ${size(s.bytes)} on this device',
                videos: [for (final x in done) x.video],
              ),
            ),
            if (all.isEmpty)
              const SliverToBoxAdapter(
                child: YfEmpty(
                  icon: Ph.downloadSimple,
                  title: 'Ready for the train.',
                  detail: 'Tap “Download” under a video, and choose the quality or only the sound.',
                ),
              ),
            SliverList.list(
              children: [
                for (final x in open)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: YfPress(
                      onTap: () => showDownload(context, x.video),
                      radius: 18,
                      color: p.surface,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(
                          spacing: 12,
                          children: [
                            SizedBox(width: 104, child: VideoThumb(x.video, radius: 12)),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 6,
                                children: [
                                  Text(
                                    app.rules.title(x.video),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: YfType.strong.copyWith(color: p.ink),
                                  ),
                                  if (s.part[x.video.id] case final n?)
                                    Going(n)
                                  else
                                    Text(
                                      s.trouble[x.video.id]?.say ?? 'It waits. Tap to go on.',
                                      style: YfType.caption.copyWith(color: p.inkSoft),
                                    ),
                                ],
                              ),
                            ),
                            YfIconButton(icon: Ph.x, label: 'Stop', onTap: () => s.remove(x.video.id)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            SliverList.separated(
              itemCount: done.length,
              separatorBuilder: (_, _) => const SizedBox(height: 14),
              itemBuilder: (_, i) => SwipeAway(
                id: done[i].video.id,
                label: 'Delete',
                onGone: () {
                  final id = done[i].video.id;
                  s.leave(id);
                  app.ctl.say('Deleted from this device.', action: 'Undo', run: () => s.stay(id));
                },
                child: VideoRow(
                  done[i].video,
                  line: [
                    if (done[i].video.channel.isNotEmpty) done[i].video.channel,
                    savedAs(done[i]),
                    size(done[i].bytes),
                  ].join(', '),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class FilesPage extends StatelessWidget {
  const FilesPage({super.key});
  @override
  Widget build(BuildContext context) => const ShelfPage(
    title: '',
    slivers: [
      SliverToBoxAdapter(
        child: CoverHead(title: 'My files', facts: 'They are only read, never moved or changed', videos: []),
      ),
      FilesShelf(),
    ],
  );
}

/// The person's own files. They are only read, never moved or changed.
class FilesShelf extends StatefulWidget {
  const FilesShelf({super.key});
  @override
  State<FilesShelf> createState() => _FilesShelfState();
}

class _FilesShelfState extends State<FilesShelf> {
  /// With how large they are.
  List<(File, int)> _files = const [];

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    try {
      final phone = Platform.isIOS || Platform.isAndroid;
      final d = await getApplicationDocumentsDirectory();
      // On a phone this folder is the app's own, and people put files there with the Files app. On a computer it is everything they have.
      if (!phone) return;
      final l = d.listSync(recursive: true).whereType<File>().where((f) => playable.hasMatch(f.path)).toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (mounted) setState(() => _files = [for (final f in l) (f, f.lengthSync())]);
    } on Object {
      // No such folder: then there are no files.
    }
  }

  Future<void> _pick() async {
    final app = context.app;
    try {
      final r = await FilePicker.pickFiles(type: FileType.any);
      final l = [
        for (final f in r)
          if (f.path != null && playable.hasMatch(f.path!)) ownVideo(f.path!),
      ];
      if (l.isEmpty) {
        if (r.isNotEmpty) app.ctl.say('yfvp does not know this kind of file.');
        return;
      }
      app.lib.queue.addAll(l.skip(1));
      await app.ctl.open(l.first);
    } on Object catch (e) {
      app.ctl.say(Failure('The file did not open.', why: '$e').say);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return SliverList.list(
      children: [
        YfPrimaryButton(label: 'Open a file', icon: Ph.folder, trailing: 'every format', onTap: _pick),
        const SizedBox(height: 14),
        if (_files.isEmpty)
          const YfEmpty(
            icon: Ph.filmStrip,
            title: 'Your own videos play here too.',
            detail: 'MKV, AVI, MOV, MP3 and the rest, with subtitles beside them. On an iPhone, put files into the folder “yfvp” in the Files app, and they show up here.',
          )
        else
          YfCard.rows([
            for (final (f, n) in _files)
              YfRow(
                icon: Ph.filmStrip,
                title: p.basenameWithoutExtension(f.path),
                detail: '${p.extension(f.path).substring(1).toUpperCase()}, ${size(n)}',
                onTap: () => app.ctl.open(ownVideo(f.path)),
              ),
          ]),
      ],
    );
  }
}
