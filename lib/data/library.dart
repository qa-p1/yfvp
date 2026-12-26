import 'package:flutter/foundation.dart';

import '../core/json.dart';
import '../core/store.dart';
import '../youtube/models.dart';
import 'settings.dart';

/// A video somebody watched, and where they stopped.
class Seen {
  Seen(this.video, this.at, this.pos);
  final Video video;
  DateTime at;
  double pos;

  double get part {
    final l = video.seconds ?? 0;
    return l > 0 ? (pos / l).clamp(0, 1).toDouble() : 0;
  }

  /// The last seconds are thanks and end cards: that counts as watched.
  bool get done => part > 0.93 || ((video.seconds ?? 0) > 0 && video.seconds! - pos < 12);
  J toJson() => {'v': video.toJson(), 'at': at.millisecondsSinceEpoch, 'pos': pos};
}

class Playlist {
  Playlist(this.id, this.name, this.videos);
  final String id;
  String name;
  final List<Video> videos;
  J toJson() => {
    'id': id,
    'name': name,
    'videos': [for (final v in videos) v.toJson()],
  };
}

class Group {
  Group(this.name, this.channels);
  String name;
  final Set<String> channels;
}

/// Speed and captions that somebody chose for one channel.
class Habit {
  Habit({this.speed, this.captions});
  double? speed;
  bool? captions;
}

/// Everything that belongs to the person. It lives in files on this device and nowhere else.
class Library extends ChangeNotifier {
  Library(this.store) {
    _load();
  }

  final Store store;
  final settings = Settings();
  final follows = <Channel>[];
  final groups = <Group>[];
  final seen = <String, Seen>{};
  final later = <Video>[];
  final lists = <Playlist>[];
  final searches = <String>[];
  final words = <String>[];
  final blocked = <Channel>[];

  /// Channels whose videos YouTube marked as made by AI.
  final aiChannels = <String>{};
  final votes = <String, int>{};
  final habits = <String, Habit>{};
  final open = <Video>[];
  final queue = <Video>[];
  final saved = <String, SavedVideo>{};

  /// Seconds watched per day, `2026-12-24`.
  final days = <String, int>{};
  int skippedSeconds = 0;

  static List<Video> _videos(Object? o) => asList(o).map(Video.fromJson).nonNulls.toList();
  static List<Channel> _channels(Object? o) => asList(o).map(Channel.fromJson).nonNulls.toList();

  void _load() {
    settings.take(store.read('settings'));
    final m = asMap(store.read('library'));
    if (m != null) take(m);
    final h = asList(asMap(store.read('history'))?['seen']);
    _takeSeen(h);
    // What was watched since the large files were written the last time.
    final n = asMap(store.read('now'));
    _takeSeen(asList(n?['seen']));
    _takeDays(n);
    for (final s in asList(asMap(store.read('saved'))?['videos']).map(SavedVideo.fromJson).nonNulls) {
      saved[s.video.id] = s;
    }
  }

  void _takeSeen(List<Object?> h) {
    for (final e in h.map(asMap)) {
      final v = Video.fromJson(e?['v']), at = asInt(e?['at']), pos = e?['pos'];
      if (v == null || at == null) continue;
      final s = Seen(v, DateTime.fromMillisecondsSinceEpoch(at), pos is num ? pos.toDouble() : 0);
      final old = seen[v.id];
      if (old == null || old.at.isBefore(s.at)) seen[v.id] = s;
    }
  }

  /// Adds what [m] has. Nothing that is here already gets lost, so taking the same file twice changes nothing.
  void take(J m) {
    void add<T>(List<T> to, List<T> from, Object Function(T) id) {
      final have = to.map(id).toSet();
      to.addAll(from.where((x) => have.add(id(x))));
    }

    add(follows, _channels(m['follows']), (c) => c.id);
    add(later, _videos(m['later']), (v) => v.id);
    add(open, _videos(m['open']), (v) => v.id);
    add(queue, _videos(m['queue']), (v) => v.id);
    add(blocked, _channels(m['blocked']), (c) => c.id);
    add(words, asList(m['words']).whereType<String>().toList(), (w) => w);
    add(searches, asList(m['searches']).whereType<String>().toList(), (w) => w);
    aiChannels.addAll(asList(m['aiChannels']).whereType<String>());
    for (final l in asList(m['lists']).map(asMap)) {
      final id = asStr(l?['id']), name = asStr(l?['name']);
      if (id == null || name == null) continue;
      final old = lists.where((x) => x.id == id).firstOrNull;
      if (old == null) {
        lists.add(Playlist(id, name, _videos(l?['videos'])));
      } else {
        add(old.videos, _videos(l?['videos']), (v) => v.id);
      }
    }
    for (final g in asList(m['groups']).map(asMap)) {
      final name = asStr(g?['name']);
      if (name == null) continue;
      final ids = asList(g?['channels']).whereType<String>();
      final old = groups.where((x) => x.name == name).firstOrNull;
      old == null ? groups.add(Group(name, ids.toSet())) : old.channels.addAll(ids);
    }
    for (final e in (asMap(m['votes']) ?? const {}).entries) {
      if (e.value case final int n) votes.putIfAbsent(e.key, () => n);
    }
    for (final e in (asMap(m['habits']) ?? const {}).entries) {
      final s = asMap(e.value)?['speed'], c = asMap(e.value)?['captions'];
      habits.putIfAbsent(e.key, () => Habit(speed: s is num ? s.toDouble() : null, captions: c is bool ? c : null));
    }
    _takeDays(m);
  }

  void _takeDays(J? m) {
    for (final e in (asMap(m?['days']) ?? const {}).entries) {
      if (e.value case final int n when n > (days[e.key] ?? 0)) days[e.key] = n;
    }
    final s = asInt(m?['skippedSeconds']) ?? 0;
    if (s > skippedSeconds) skippedSeconds = s;
  }

  J toJson() => {
    'follows': [for (final c in follows) c.toJson()],
    'groups': [
      for (final g in groups) {'name': g.name, 'channels': g.channels.toList()},
    ],
    'later': [for (final v in later) v.toJson()],
    'lists': [for (final l in lists) l.toJson()],
    'searches': searches,
    'words': words,
    'blocked': [for (final c in blocked) c.toJson()],
    'aiChannels': aiChannels.toList(),
    'votes': votes,
    'habits': {
      for (final e in habits.entries) e.key: {'speed': ?e.value.speed, 'captions': ?e.value.captions},
    },
    'open': [for (final v in open) v.toJson()],
    'queue': [for (final v in queue) v.toJson()],
    'days': days,
    'skippedSeconds': skippedSeconds,
  };

  /// One file with everything, to keep or to take to another device.
  J everything() => {
    'yfvp': 1,
    'settings': settings.toJson(),
    ...toJson(),
    'seen': [for (final s in seen.values) s.toJson()],
  };

  void takeEverything(J m, {bool withSettings = true}) {
    if (withSettings) settings.take(m['settings']);
    take(m);
    _takeSeen(asList(m['seen']));
    save(history: true, settings: true);
  }

  void save({bool history = false, bool settings = false, bool files = false}) {
    store.write('library', toJson);
    if (settings) store.write('settings', this.settings.toJson);
    if (history) _writeSeen();
    if (files)
      store.write(
        'saved',
        () => {
          'videos': [for (final s in saved.values) s.toJson()],
        },
      );
    notifyListeners();
  }

  void set(void Function(Settings s) change) {
    change(settings);
    store.write('settings', settings.toJson);
    notifyListeners();
  }

  // Channels

  bool isFollowing(String? id) => id != null && follows.any((c) => c.id == id);

  void follow(Channel c, bool on) {
    follows.removeWhere((x) => x.id == c.id);
    if (on) follows.insert(0, c);
    save();
  }

  void block(Channel c, bool on) {
    blocked.removeWhere((x) => x.id == c.id);
    if (on) blocked.insert(0, c);
    save();
  }

  // Lists

  bool isLater(String id) => later.any((v) => v.id == id);

  void setLater(Video v, bool on) {
    later.removeWhere((x) => x.id == v.id);
    if (on) later.insert(0, v);
    save();
  }

  /// Back to where it stood.
  void putBack(List<Video> l, int at, Video v) {
    if (l.any((x) => x.id == v.id)) return;
    l.insert(at.clamp(0, l.length), v);
    save();
  }

  bool seenAll(Video v) => seen[v.id]?.done ?? false;

  Playlist addList(String name) {
    final l = Playlist('l${DateTime.now().microsecondsSinceEpoch}', name.trim(), []);
    lists.insert(0, l);
    save();
    return l;
  }

  void inList(Playlist l, Video v, bool on) {
    l.videos.removeWhere((x) => x.id == v.id);
    if (on) l.videos.add(v);
    save();
  }

  // Tabs and queue

  void openTab(Video v, {bool front = false}) {
    final i = open.indexWhere((x) => x.id == v.id);
    if (i >= 0) {
      open[i] = v;
    } else {
      front ? open.insert(0, v) : open.add(v);
      if (open.length > 60) open.removeAt(0);
    }
    save();
  }

  /// More is known about a video now, such as its name when it came as a bare link.
  void renew(Video v) {
    for (final l in [open, later, for (final x in lists) x.videos]) {
      final i = l.indexWhere((x) => x.id == v.id);
      if (i >= 0 && l[i].unnamed) l[i] = v;
    }
  }

  void closeTab(String id) {
    open.removeWhere((v) => v.id == id);
    save();
  }

  /// The queue changed without anybody having to see it at once.
  void setDirtyQueue() => store.write('library', toJson);

  void playNext(Video v) {
    queue.removeWhere((x) => x.id == v.id);
    queue.insert(0, v);
    save();
  }

  void playLast(Video v) {
    if (!queue.any((x) => x.id == v.id)) queue.add(v);
    save();
  }

  // History

  static String day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  int get today => days[day(DateTime.now())] ?? 0;

  /// True when something was watched that only stands in the small file yet.
  bool _behind = false;

  void _writeSeen() {
    _behind = false;
    store
      ..write(
        'history',
        () => {
          'seen': [for (final s in seen.values) s.toJson()],
        },
      )
      ..write('now', () => null);
  }

  /// Puts what was watched into the large files. Done when a video stops, not while it plays.
  void settle() {
    if (!_behind) return;
    _writeSeen();
    store.write('library', toJson);
  }

  /// Called every few seconds while something plays. Thousands of videos would be written each time, so only this one is.
  void watched(Video v, double pos, int seconds, {bool quiet = true}) {
    final old = seen.remove(v.id);
    seen[v.id] = Seen(v.seconds == null && old != null ? old.video : v, DateTime.now(), pos);
    if (seen.length > 5000) seen.remove(seen.keys.first);
    final d = day(DateTime.now());
    days[d] = (days[d] ?? 0) + seconds;
    _behind = true;
    if (!quiet) {
      settle();
      notifyListeners();
      return;
    }
    store.write(
      'now',
      () => {
        'seen': [?seen[v.id]?.toJson()],
        'days': {d: days[d]},
        'skippedSeconds': skippedSeconds,
      },
    );
  }

  List<Seen> get history => seen.values.toList().reversed.toList();

  /// Started, but not finished, newest first.
  List<Seen> get unfinished =>
      history.where((s) => !s.done && s.pos > 20 && !s.video.live && !s.video.short).take(20).toList();

  void forgetSeen(String id) {
    seen.remove(id);
    save(history: true);
  }

  void rememberSeen(Seen s) {
    seen[s.video.id] = s;
    // By time again, because the newest stands last.
    final l = seen.entries.toList()..sort((a, b) => a.value.at.compareTo(b.value.at));
    seen
      ..clear()
      ..addEntries(l);
    save(history: true);
  }

  void clearHistory() {
    seen.clear();
    searches.clear();
    save(history: true);
  }

  void searched(String q) {
    searches.remove(q);
    searches.insert(0, q);
    if (searches.length > 30) searches.removeLast();
    save();
  }

  /// Everything goes. What is on the disk and what is in memory.
  Future<void> erase() async {
    await store.erase();
    for (final l in <List<Object>>[follows, groups, later, lists, searches, words, blocked, open, queue]) {
      l.clear();
    }
    seen.clear();
    votes.clear();
    habits.clear();
    days.clear();
    saved.clear();
    aiChannels.clear();
    skippedSeconds = 0;
    _behind = false;
    settings.take(Settings().toJson());
    notifyListeners();
  }
}

/// A video whose picture and sound lie on this device, or are on their way.
class SavedVideo {
  SavedVideo({
    required this.video,
    required this.at,
    this.height = 1080,
    this.folder = false,
    this.picture,
    this.sound,
    this.bytes = 0,
    this.done = false,
    this.text = '',
    this.loudness,
  });
  final Video video;
  final DateTime at;

  /// What was asked for. 0 is only the sound.
  final int height;

  /// True when it came in many small pieces, which lie in a folder of their own.
  bool folder;
  Format? picture;
  Format? sound;
  int bytes;
  bool done;
  String text;

  /// How much louder than others it is, as YouTube measured it.
  double? loudness;

  bool get onlySound => height == 0;

  static J _format(Format f) => {
    'itag': f.itag,
    'url': f.url,
    'mime': f.mime,
    'codec': f.codec,
    'width': f.width,
    'height': f.height,
    'fps': f.fps,
    'bitrate': f.bitrate,
    'bytes': ?f.bytes,
    if (f.init case (final a, final b)) 'init': [a, b],
    if (f.index case (final a, final b)) 'index': [a, b],
  };

  static Format? _read(Object? o) {
    final m = asMap(o);
    if (m == null || m['url'] is! String) return null;
    (int, int)? pair(String k) => switch (m[k]) {
      [final int a, final int b] => (a, b),
      _ => null,
    };
    return Format(
      itag: asInt(m['itag']) ?? 0,
      url: m['url']! as String,
      mime: asStr(m['mime']) ?? '',
      codec: asStr(m['codec']) ?? '',
      width: asInt(m['width']) ?? 0,
      height: asInt(m['height']) ?? 0,
      fps: asInt(m['fps']) ?? 0,
      bitrate: asInt(m['bitrate']) ?? 0,
      bytes: asInt(m['bytes']),
      init: pair('init'),
      index: pair('index'),
    );
  }

  J toJson() => {
    'video': video.toJson(),
    'at': at.millisecondsSinceEpoch,
    if (picture != null) 'picture': _format(picture!),
    if (sound != null) 'sound': _format(sound!),
    'bytes': bytes,
    'done': done,
    'height': height,
    if (folder) 'folder': true,
    'text': text,
    'loudness': ?loudness,
  };

  static SavedVideo? fromJson(Object? o) {
    final m = asMap(o), v = Video.fromJson(m?['video']);
    if (m == null || v == null) return null;
    return SavedVideo(
      video: v,
      at: DateTime.fromMillisecondsSinceEpoch(asInt(m['at']) ?? 0),
      picture: _read(m['picture']),
      sound: _read(m['sound']),
      bytes: asInt(m['bytes']) ?? 0,
      done: m['done'] == true,
      // Those from before the choice were always whole videos.
      height: asInt(m['height']) ?? 1080,
      folder: m['folder'] == true,
      text: asStr(m['text']) ?? '',
      loudness: m['loudness'] is num ? (m['loudness']! as num).toDouble() : null,
    );
  }
}
