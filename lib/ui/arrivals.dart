import 'dart:io';

import '../core/failure.dart';
import '../data/files.dart';
import '../pages/channel.dart';
import '../pages/playlist.dart';
import '../youtube/links.dart';
import '../youtube/models.dart';
import 'app.dart';
import 'menu.dart';

/// Something came from outside: shared by another app, dropped on the window, or given to yfvp when it was opened.
Future<void> arrive(App app, List<String> things, {String? name}) async {
  final all = things.map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
  if (all.isEmpty) return;
  if (!app.lib.settings.welcomed) app.lib.set((s) => s.welcomed = true);
  // The pages may not be there yet when yfvp was only just opened.
  for (var i = 0; i < 100 && app.nav.currentState == null; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }

  final videos = <Video>[
    for (final t in all)
      if (t.startsWith('content://')) ownVideo(t, name: name),
    ...ownVideos([
      for (final t in all)
        if (t.startsWith('file://')) Uri.parse(t).toFilePath() else if (!t.contains('://')) File(t).absolute.path,
    ]),
  ];
  double? at;
  for (final t in all.where((t) => !t.startsWith('content://') && !t.startsWith('file://'))) {
    final Goal? g;
    try {
      g = await app.yt.goal(t);
    } on Failure catch (f) {
      app.ctl.say(f.say);
      return;
    }
    switch (g) {
      case ToVideo():
        if (videos.isEmpty && g.at > 0) at = g.at;
        videos.add(Video(id: g.id, title: 'Video'));
      case ToChannel(:final id):
        return openPageOf(app, ChannelPage(id: id));
      case ToList(:final id):
        return openPageOf(app, PlaylistPage.youtube(id, ''));
      case ToName() || null:
        break;
    }
  }
  if (videos.isEmpty) {
    app.ctl.say('yfvp does not know what to do with this.');
    return;
  }
  app.lib.queue.addAll(videos.skip(1));
  await app.ctl.open(videos.first, at: at);
}
