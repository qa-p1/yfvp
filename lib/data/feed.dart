import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/failure.dart';
import '../core/json.dart';
import '../core/store.dart';
import '../youtube/account.dart';
import '../youtube/models.dart';
import '../youtube/youtube.dart';
import 'library.dart';

/// One list on the home page.
class FeedList {
  List<Video> videos = [];
  String? next;
  DateTime? at;
  bool loading = false;
  Failure? failure;

  /// Why a video is in Discover.
  final why = <String, String>{};

  bool get old => at == null || DateTime.now().difference(at!).inMinutes > 15;
}

enum FeedKind { following, mine, discover }

class Feeds extends ChangeNotifier {
  Feeds(this.yt, this.account, this.lib, this.store) {
    final m = asMap(store.read('feed'));
    final f = lists[FeedKind.following]!;
    f.videos = asList(m?['videos']).map(Video.fromJson).nonNulls.toList();
  }

  final YouTube yt;
  final Account account;
  final Library lib;
  final Store store;
  final lists = {for (final k in FeedKind.values) k: FeedList()};

  /// How many channels were asked, of how many.
  (int, int) progress = (0, 0);

  /// Puts videos into Following without asking anybody.
  @visibleForTesting
  void show(List<Video> v) {
    lists[FeedKind.following]!
      ..videos = v
      ..at = DateTime.now();
    notifyListeners();
  }

  Future<void> load(FeedKind k, {bool fresh = false}) async {
    final f = lists[k]!;
    if (f.loading || (!fresh && !f.old)) return;
    f
      ..loading = true
      ..failure = null;
    notifyListeners();
    try {
      switch (k) {
        case FeedKind.following:
          await _following(f);
        case FeedKind.mine:
          final p = await account.home();
          f
            ..videos = p.videos
            ..next = p.next;
        case FeedKind.discover:
          await _discover(f);
      }
      f.at = DateTime.now();
    } on Failure catch (e) {
      f.failure = e;
    } on Object catch (e) {
      f.failure = Failure('That did not work.', why: '$e');
    }
    f.loading = false;
    notifyListeners();
  }

  /// Ten more, when somebody asks for them.
  Future<void> more(FeedKind k) async {
    final f = lists[k]!;
    if (f.loading || f.next == null) return;
    f.loading = true;
    notifyListeners();
    try {
      final p = await account.home(f.next);
      final have = f.videos.map((v) => v.id).toSet();
      f
        ..videos.addAll(p.videos.where((v) => have.add(v.id)))
        ..next = p.next;
    } on Failure catch (e) {
      f.failure = e;
    }
    f.loading = false;
    notifyListeners();
  }

  /// Asks each channel for its newest videos, eight at a time, with the smallest question there is.
  Future<void> _following(FeedList f) async {
    final all = List.of(lib.follows);
    progress = (0, all.length);
    final byId = {for (final v in f.videos) v.id: v};
    final found = <String, Video>{};
    Failure? broken;
    var i = 0;
    Future<void> work() async {
      while (i < all.length) {
        final c = all[i++];
        try {
          for (final v in await yt.newest(c.id)) {
            found[v.id] = (byId[v.id] ?? v).copyWith(
              views: v.views,
              avatar: c.avatar,
              channel: c.name,
              channelId: c.id,
            );
          }
        } on Failure catch (e) {
          broken = e;
          if (e.kind == Trouble.offline) return;
        }
        progress = (progress.$1 + 1, all.length);
        if (progress.$1 % 8 == 0) notifyListeners();
      }
    }

    await Future.wait([for (var n = 0; n < 8; n++) work()]);
    if (found.isEmpty && broken != null) throw broken!;
    final ids = all.map((c) => c.id).toSet();
    // A channel that did not answer keeps the videos it had.
    for (final v in f.videos) {
      if (ids.contains(v.channelId)) found.putIfAbsent(v.id, () => v);
    }
    f.videos = found.values.toList()..sort((a, b) => (b.at ?? DateTime(2000)).compareTo(a.at ?? DateTime(2000)));
    if (f.videos.length > 600) f.videos = f.videos.sublist(0, 600);
    store.write(
      'feed',
      () => {
        'videos': [for (final v in f.videos) v.toJson()],
      },
    );
  }

  /// Made here, from what the person finished lately: what YouTube puts beside those videos, mixed. Nobody else learns of it.
  Future<void> _discover(FeedList f) async {
    final from = lib.history
        .where((s) => s.part > 0.4 && !s.video.mine && !s.video.short)
        .take(6)
        .map((s) => s.video)
        .toList();
    final pages = await Future.wait([
      for (final v in from)
        yt
            .about(v.id)
            .then<List<Video>>(
              (a) => a.related,
              onError: (Object e) {
                if (e is Failure && e.kind == Trouble.offline) throw e;
                return const <Video>[];
              },
            ),
    ]);
    f.why.clear();
    final out = <Video>[],
        have = <String>{...from.map((v) => v.id), ...lib.seen.values.where((s) => s.done).map((s) => s.video.id)};
    for (var row = 0; row < 12; row++) {
      for (var i = 0; i < pages.length; i++) {
        if (row >= pages[i].length) continue;
        final v = pages[i][row];
        if (!have.add(v.id)) continue;
        f.why[v.id] = 'Because you watched “${from[i].title}”';
        out.add(v);
      }
    }
    f.videos = out.take(40).toList();
  }

  void forget() {
    for (final f in lists.values) {
      f
        ..videos = []
        ..next = null
        ..at = null
        ..failure = null
        ..why.clear();
    }
    notifyListeners();
  }
}
