import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../core/say.dart';
import '../ui/app.dart';
import '../ui/bits.dart';
import '../ui/menu.dart';
import '../ui/sheets.dart';
import '../youtube/models.dart';
import 'playlist.dart';
import 'search.dart' show ChannelRow, YfScrollChips;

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
        child: CustomScrollView(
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
                                  onTap: () => lib.closeTab(v.id),
                                  label: 'Close',
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(10, 6, 6, 10),
                                    child: Container(
                                      width: 28,
                                      height: 28,
                                      decoration: const BoxDecoration(color: Color(0xCC0B0C0D), shape: BoxShape.circle),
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
    );
  }
}

enum _Shelf { later, lists, saved, follows, history, files }

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  _Shelf _s = _Shelf.later;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final app = context.app, lib = app.lib, c = context.yf;
    return ListenableBuilder(
      listenable: Listenable.merge([lib, app.saver]),
      builder: (context, _) => SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Text('Library', style: YfType.headline.copyWith(color: c.ink)),
                  ),
                  YfScrollChips<_Shelf>(
                    value: _s,
                    choices: const [
                      YfChoice(_Shelf.later, 'Watch later', icon: Ph.clock),
                      YfChoice(_Shelf.lists, 'Playlists', icon: Ph.playlist),
                      YfChoice(_Shelf.saved, 'Saved', icon: Ph.downloadSimple),
                      YfChoice(_Shelf.follows, 'Channels', icon: Ph.users),
                      YfChoice(_Shelf.history, 'History', icon: Ph.clockCounterClockwise),
                      YfChoice(_Shelf.files, 'My files', icon: Ph.folder),
                    ],
                    onChanged: (s) => setState(() {
                      _s = s;
                      _q = '';
                    }),
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, bottomRoom(context)),
              sliver: SliverConstrainedCrossAxis(
                maxExtent: 760,
                sliver: switch (_s) {
                  _Shelf.later => _later(context),
                  _Shelf.lists => _lists(context),
                  _Shelf.saved => _saved(context),
                  _Shelf.follows => _follows(context),
                  _Shelf.history => _history(context),
                  _Shelf.files => const FilesShelf(),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _note(String t) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(t, style: YfType.caption.copyWith(color: context.yf.inkSoft)),
    ),
  );

  Widget _find(String hint) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: YfField(
        key: ValueKey(_s),
        hint: hint,
        icon: Ph.magnifyingGlass,
        onPage: true,
        onChanged: (t) => setState(() => _q = t.trim().toLowerCase()),
      ),
    ),
  );

  Widget _rows(List<Video> v, {String Function(int i)? line, Widget Function(int i)? trailing}) => SliverList.separated(
    itemCount: v.length,
    separatorBuilder: (_, _) => const SizedBox(height: 12),
    itemBuilder: (_, i) => VideoRow(v[i], line: line?.call(i), trailing: trailing?.call(i)),
  );

  Widget _later(BuildContext context) {
    final lib = context.app.lib, l = lib.later;
    if (l.isEmpty)
      return const SliverToBoxAdapter(
        child: YfEmpty(
          icon: Ph.clock,
          title: 'Nothing waits here.',
          detail: 'Tap “Later” under a video, or hold it in any list.',
        ),
      );
    final secs = l.fold(0, (a, v) => a + (v.seconds ?? 0));
    return SliverMainAxisGroup(
      slivers: [
        _note('${l.length} ${l.length == 1 ? 'video' : 'videos'}${secs > 0 ? ', ${longTime(secs)} in total' : ''}'),
        _rows(l),
      ],
    );
  }

  Widget _lists(BuildContext context) {
    final lib = context.app.lib, c = context.yf;
    return SliverList.list(
      children: [
        for (final l in lib.lists)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: YfCard(
              onTap: () => openPage(context, PlaylistPage.mine(l)),
              padding: const EdgeInsets.all(12),
              child: Row(
                spacing: 12,
                children: [
                  SizedBox(
                    width: 112,
                    child: l.videos.isEmpty
                        ? AspectRatio(
                            aspectRatio: 16 / 9,
                            child: DecoratedBox(
                              decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(14)),
                              child: Icon(Ph.playlist, color: c.accentText),
                            ),
                          )
                        : VideoThumb(l.videos.first, radius: 14),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          l.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: YfType.title.copyWith(color: c.ink),
                        ),
                        Text('${l.videos.length} videos', style: YfType.caption.copyWith(color: c.inkSoft)),
                      ],
                    ),
                  ),
                  Icon(Ph.caretRight, size: 17, color: c.inkFaint),
                ],
              ),
            ),
          ),
        NewList(onNamed: lib.addList),
      ],
    );
  }

  Widget _saved(BuildContext context) {
    final app = context.app, lib = app.lib, s = app.saver, c = context.yf;
    final done = lib.saved.values.where((x) => x.done).toList()..sort((a, b) => b.at.compareTo(a.at));
    if (done.isEmpty && s.part.isEmpty && s.trouble.isEmpty) {
      return const SliverToBoxAdapter(
        child: YfEmpty(
          icon: Ph.downloadSimple,
          title: 'Nothing saved yet.',
          detail: 'Tap “Download” under a video. It plays without internet then, for as long as you keep it.',
        ),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        if (done.isNotEmpty) _note('${done.length} ${done.length == 1 ? 'video' : 'videos'}, ${size(s.bytes)}'),
        SliverList.list(
          children: [
            for (final e in s.part.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: YfCard(
                  progress: e.value,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          lib.seen[e.key]?.video.title ?? 'A video',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: YfType.strong.copyWith(color: c.ink),
                        ),
                      ),
                      Text('${(e.value * 100).round()}%', style: YfType.number.copyWith(color: c.ink)),
                      YfIconButton(icon: Ph.x, label: 'Stop', onTap: () => s.remove(e.key)),
                    ],
                  ),
                ),
              ),
            for (final e in s.trouble.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: YfCard(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(e.value.say, style: YfType.body.copyWith(color: c.warn)),
                      ),
                      YfIconButton(icon: Ph.x, label: 'All right', onTap: () => s.remove(e.key)),
                    ],
                  ),
                ),
              ),
          ],
        ),
        _rows(
          [for (final x in done) x.video],
          line: (i) =>
              '${size(done[i].bytes)}, ${qualityText(rung(done[i].picture?.width ?? 0, done[i].picture?.height ?? 0))}',
        ),
      ],
    );
  }

  Widget _follows(BuildContext context) {
    final lib = context.app.lib;
    if (lib.follows.isEmpty)
      return const SliverToBoxAdapter(
        child: YfEmpty(icon: Ph.users, title: 'You follow nobody yet.', detail: 'Tap “Follow” under a video.'),
      );
    final l = _q.isEmpty ? lib.follows : lib.follows.where((c) => c.name.toLowerCase().contains(_q)).toList();
    return SliverMainAxisGroup(
      slivers: [
        if (lib.follows.length > 8) _find('Find one of ${lib.follows.length} channels'),
        SliverList.separated(
          itemCount: l.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) => ChannelRow(l[i]),
        ),
      ],
    );
  }

  Widget _history(BuildContext context) {
    final app = context.app, lib = app.lib;
    final all = lib.history;
    if (all.isEmpty)
      return const SliverToBoxAdapter(
        child: YfEmpty(
          icon: Ph.clockCounterClockwise,
          title: 'Nothing watched yet.',
          detail: 'What you watch is remembered here, on this device.',
        ),
      );
    final l = _q.isEmpty
        ? all
        : all.where((s) => '${s.video.title} ${s.video.channel}'.toLowerCase().contains(_q)).toList();
    return SliverMainAxisGroup(
      slivers: [
        _find('Find something you watched'),
        SliverToBoxAdapter(
          child: Align(
            alignment: Alignment.centerRight,
            child: TextLink(
              'Forget all of it',
              onTap: () async {
                if (await ask(
                  context,
                  title: 'Forget what you watched?',
                  text: 'Where you stopped goes too. Playlists and channels stay.',
                  yes: 'Forget it',
                ))
                  lib.clearHistory();
              },
            ),
          ),
        ),
        _rows(
          [for (final s in l) s.video],
          line: (i) => '${l[i].done ? 'Finished' : 'Stopped at ${clock(l[i].pos)}'}, ${ago(l[i].at)}',
          trailing: (i) =>
              YfIconButton(icon: Ph.x, label: 'Forget this one', onTap: () => lib.forgetSeen(l[i].video.id)),
        ),
      ],
    );
  }
}

/// The person's own files. They are only read, never moved or changed.
class FilesShelf extends StatefulWidget {
  const FilesShelf({super.key});
  @override
  State<FilesShelf> createState() => _FilesShelfState();
}

class _FilesShelfState extends State<FilesShelf> {
  static final _kinds = RegExp(
    r'\.(mp4|m4v|mov|mkv|webm|avi|wmv|flv|ts|m2ts|mpg|mpeg|3gp|ogv|mp3|m4a|aac|flac|opus|ogg|wav)$',
    caseSensitive: false,
  );
  List<File> _files = const [];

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
      final l = d.listSync(recursive: true).whereType<File>().where((f) => _kinds.hasMatch(f.path)).toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (mounted) setState(() => _files = l);
    } on Object {
      // No such folder: then there are no files.
    }
  }

  static Video _video(String path) => Video(
    // By name, because the folder of an app gets another path with every update on an iPhone.
    id: 'f${sha1.convert(utf8.encode(p.basename(path))).toString().substring(0, 16)}',
    title: p.basenameWithoutExtension(path),
    file: path,
  );

  Future<void> _pick() async {
    final app = context.app;
    try {
      final r = await FilePicker.pickFiles(type: FileType.any);
      final l = [
        for (final f in r)
          if (f.path != null && _kinds.hasMatch(f.path!)) _video(f.path!),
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
            for (final f in _files)
              YfRow(
                icon: Ph.filmStrip,
                title: p.basenameWithoutExtension(f.path),
                detail: '${p.extension(f.path).substring(1).toUpperCase()}, ${size(f.lengthSync())}',
                onTap: () => app.ctl.open(_video(f.path)),
              ),
          ]),
      ],
    );
  }
}
