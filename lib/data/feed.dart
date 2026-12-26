import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/failure.dart';
import '../core/json.dart';
import '../core/store.dart';
import '../youtube/account.dart';
import '../youtube/models.dart';
import '../youtube/youtube.dart';
import 'library.dart';

/// One list of videos that is made new from time to time.
class FeedList {
  List<Video> videos = [];
  String? next;
  DateTime? at;
  bool loading = false;
  Failure? failure;

  /// The channels that were asked. Somebody followed since then is a reason to ask again.
  Set<String> asked = const {};

  /// The names of the rows YouTube put the videos in, and which stood there.
  final shelves = <String, Set<String>>{};

  /// Newer videos that came while somebody was reading the list. They wait until they are wanted.
  void Function()? waiting;

  bool get old => at == null || DateTime.now().difference(at!).inMinutes > 15;
}

enum FeedKind { following, mine }

class Feeds extends ChangeNotifier {
  Feeds(this.yt, this.account, this.lib, this.store) {
    final m = asMap(store.read('feed'));
    final f = lists[FeedKind.following]!;
    final when = asInt(m?['at']);
    f
      ..videos = asList(m?['videos']).map(Video.fromJson).nonNulls.toList()
      ..at = when == null ? null : DateTime.fromMillisecondsSinceEpoch(when)
      ..asked = asList(m?['asked']).whereType<String>().toSet();
    if (asMap(store.read('mine')) case final m?) {
      final at = asInt(m['at']);
      final f = lists[FeedKind.mine]!
        ..videos = asList(m['videos']).map(Video.fromJson).nonNulls.toList()
        ..next = asStr(m['next'])
        ..at = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
      for (final e in (asMap(m['shelves']) ?? const {}).entries) {
        f.shelves[e.key] = asList(e.value).whereType<String>().toSet();
      }
    }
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
      ..at = DateTime.now()
      ..asked = {for (final c in lib.follows) c.id};
    notifyListeners();
  }

  /// The first videos of the signed-in feed. They are kept, so the next start shows them at once.
  void put(FeedKind k, Page p) {
    final f = lists[k]!
      ..videos = p.videos
      ..next = p.next
      ..at = DateTime.now()
      ..shelves.clear();
    _name(f, p);
    if (k == FeedKind.mine) {
      final m = {
        'at': f.at!.millisecondsSinceEpoch,
        'next': ?f.next,
        'shelves': {for (final e in f.shelves.entries) e.key: e.value.toList()},
        'videos': [for (final v in f.videos) v.toJson()],
      };
      store.write('mine', () => m);
    }
    notifyListeners();
  }

  static void _name(FeedList f, Page p) {
    for (final s in p.shelves) {
      if (s.title.isNotEmpty) (f.shelves[s.title] ??= {}).addAll(s.videos.map((v) => v.id));
    }
  }

  /// Shows what was waiting.
  void take(FeedKind k) {
    final f = lists[k]!, now = f.waiting;
    if (now == null) return;
    f.waiting = null;
    now();
    notifyListeners();
  }

  /// With [reading], nothing moves under the finger: what is new waits then.
  Future<void> load(FeedKind k, {bool fresh = false, bool Function()? reading}) async {
    final f = lists[k]!;
    final more = k == FeedKind.following && lib.follows.any((c) => !f.asked.contains(c.id));
    if (f.loading || (!fresh && !f.old && !more)) return;
    f
      ..loading = true
      ..failure = null
      ..waiting = null;
    notifyListeners();
    try {
      final void Function() now;
      switch (k) {
        case FeedKind.following:
          final l = await _following(f);
          now = () => f.videos = l;
        case FeedKind.mine:
          final p = await account.home();
          // Somebody signed out while it was on its way.
          now = account.signedIn ? () => put(k, p) : () {};
      }
      f.at = DateTime.now();
      final wait = !fresh && f.videos.isNotEmpty && (reading?.call() ?? false);
      wait ? f.waiting = now : now();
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
      _name(f, p);
    } on Failure catch (e) {
      f.failure = e;
    } on Object catch (e) {
      f.failure = Failure('That did not work.', why: '$e');
    }
    f.loading = false;
    notifyListeners();
  }

  /// Asks each channel for its newest videos, eight at a time, with the smallest question there is.
  Future<List<Video>> _following(FeedList f) async {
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
    final ids = f.asked = all.map((c) => c.id).toSet();
    // A channel that did not answer keeps the videos it had.
    for (final v in f.videos) {
      if (ids.contains(v.channelId)) found.putIfAbsent(v.id, () => v);
    }
    var l = found.values.toList()..sort((a, b) => (b.at ?? DateTime(2000)).compareTo(a.at ?? DateTime(2000)));
    if (l.length > 600) l = l.sublist(0, 600);
    final at = DateTime.now().millisecondsSinceEpoch;
    store.write(
      'feed',
      () => {
        'at': at,
        'asked': ids.toList(),
        'videos': [for (final v in l) v.toJson()],
      },
    );
    return l;
  }

  static void _empty(FeedList f) => f
    ..videos = []
    ..next = null
    ..at = null
    ..failure = null
    ..waiting = null
    ..shelves.clear();

  /// Somebody signed out. Their feed goes with them, also from the device.
  void leave() {
    _empty(lists[FeedKind.mine]!);
    store.write('mine', () => null);
    notifyListeners();
  }

  void forget() {
    lists.values.forEach(_empty);
    notifyListeners();
  }
}
