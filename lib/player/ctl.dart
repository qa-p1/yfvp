import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Size;

import '../core/failure.dart';
import '../core/say.dart';
import '../core/web.dart';
import '../ui/web_image.dart';
import '../data/files.dart';
import '../data/library.dart';
import '../data/rules.dart';
import '../data/settings.dart';
import '../youtube/account.dart';
import '../youtube/captions.dart';
import '../youtube/extras.dart';
import '../youtube/models.dart';
import '../youtube/parse.dart' show chaptersIn;
import '../youtube/resolver.dart';
import '../youtube/youtube.dart';
import 'engine.dart';
import '../data/saver.dart';
import 'feed.dart';
import 'hls.dart';

/// A short note over the video: "Skipped the intro", with a way back.
class Note {
  Note(this.text, {this.action, this.run});
  final String text;
  final String? action;
  final void Function()? run;
}

enum Sleep { off, end, time }

/// What stands below or beside a video. The facts are a page of their own only on the whole screen.
enum Beside { comments, next, parts, words, about }

/// Everything about the video that is on: what plays, what comes next, what is skipped, how fast, how long still.
/// The screens only show it and pass on what a finger did.
class Ctl extends ChangeNotifier {
  Ctl({
    required this.yt,
    required this.resolver,
    required this.lib,
    required this.rules,
    required this.web,
    required this.pictures,
    required this.hls,
    required this.saver,
    required this.account,
    required this.makeEngine,
  }) {
    lib.addListener(_aroundButtons);
  }

  final YouTube yt;
  final Resolver resolver;
  final Library lib;
  final Rules rules;
  final Web web;
  final Pictures pictures;
  final LocalHls hls;
  final Saver saver;
  final Account account;
  final Engine Function(Video v) makeEngine;

  Engine? engine;
  Video? video;
  Stream? stream;
  About? about;
  Votes? votes;
  List<Part> parts = const [];
  List<Line> lines = const [];
  Caption? caption;
  Failure? failure;

  /// Why nothing is known about the video beside itself: no comments, no chapters, nothing that comes next.
  Failure? aboutFailure;

  /// The captions are translated into this language.
  String? captionInto;

  /// The watch page is open. When it is not, the video plays on as a small bar.
  bool shown = false;
  bool loading = false;
  bool full = false;

  /// What is open beside the video on the whole screen, and what is chosen below it on its page.
  Beside? beside, tab;

  /// Goes up when somebody wants to see what stands below the video.
  final look = ValueNotifier<int>(0);
  bool fill = false;
  bool listening = false;
  bool locked = false;
  double speed = 1;

  /// While a finger rests on the video. [held] stays after letting go when the finger slid up first.
  double? holding;
  bool held = false;

  int? quality;
  bool repeat = false;
  double? from, to;
  Sleep sleep = Sleep.off;
  DateTime? sleepAt;

  /// The number of ways to this video that failed.
  int tries = 0;
  final note = ValueNotifier<Note?>(null);

  /// A part that could be skipped, with a button because the person wants to be asked.
  final offer = ValueNotifier<Part?>(null);

  /// What plays after this one. It is shown in the last seconds, with a way to stay here.
  final coming = ValueNotifier<Video?>(null);
  static const _soon = 8;
  bool _stay = false;

  final before = <Video>[];
  Timer? _noteTimer, _clock;

  /// Where this video begins, for as long as the player still holds the one before it.
  double _start = 0;
  bool _there = false;

  /// The person wants it to play. A player that broke, or that is still opening, does not know that.
  bool _wanted = true;

  String? _limitSaid;
  final _skipped = <Part>{};
  int _turn = 0;
  int _sinceSave = 0;

  /// Where the player should have begun, until it has, and for how many seconds it has not.
  double? _from;

  /// Where a person went while it was still being opened.
  double? _jump;

  /// What the player had against the video while it was still being opened.
  String? _early;
  int _still = 0;

  /// Seconds that it has been waiting for more in the middle, that it has played well since, and that it has been offline.
  int _hung = 0, _well = 0, _dark = 0;

  /// This video has already played, so it is the way to it that is slow, not the video that is broken.
  bool _knownGood = false;
  double _lastTold = 0;
  bool _calledIt = false;
  DateTime? _started;

  double get at => _there ? engine?.at.value ?? 0 : _start;
  double get length => max(_there ? engine?.length.value ?? 0 : 0, video?.seconds?.toDouble() ?? 0);
  bool get playing => engine?.playing.value ?? false;
  Settings get set => lib.settings;

  /// It is over, and nothing followed.
  bool get over => !playing && !loading && video != null && !video!.live && length > 0 && at > length - 0.8;

  /// From the page of the video, or out of its description as long as that has not come, or without internet.
  List<Chapter> get chapters => about == null ? _written : about!.chapters;
  List<Chapter> _written = const [];

  /// What YouTube puts beside it. It goes on when somebody reads to its end.
  List<Video> get related => _more.isEmpty ? about?.related ?? const [] : [...about!.related, ..._more];
  final _more = <Video>[];
  String? _relatedNext;
  bool _asking = false;
  bool get moreToCome => _relatedNext != null;

  Future<void> moreRelated() async {
    final t = _relatedNext, turn = _turn;
    if (t == null || _asking) return;
    _asking = true;
    try {
      final p = await yt.moreRelated(t);
      if (turn != _turn) return;
      final have = {video?.id, for (final v in related) v.id};
      final fresh = p.videos.where((v) => have.add(v.id)).toList();
      _more.addAll(fresh);
      _relatedNext = fresh.isEmpty ? null : p.next;
    } on Object {
      // What is there is enough.
      if (turn == _turn) _relatedNext = null;
    } finally {
      _asking = false;
      if (turn == _turn) notifyListeners();
    }
  }

  /// What the channel wrote below it.
  String get text => about?.text ?? stream?.text ?? lib.saved[video?.id]?.text ?? '';
  double get now => holding ?? speed;

  Chapter? get chapter => chapters.where((c) => c.start <= at + 0.05).lastOrNull;

  // Opening

  Future<void> open(Video v, {double? at, bool show = true, bool fromTab = false}) async {
    if (video?.id == v.id && failure == null && engine != null) {
      shown = show || shown;
      if (at != null) seek(at);
      notifyListeners();
      return;
    }
    final old = video;
    if (old != null && old.id != v.id) before.add(old);
    if (before.length > 50) before.removeAt(0);
    _save();
    lib.settle();
    final turn = ++_turn;
    video = v;
    stream = null;
    about = null;
    aboutFailure = null;
    votes = null;
    parts = const [];
    lines = const [];
    caption = null;
    captionInto = null;
    failure = null;
    _written = const [];
    _more.clear();
    _relatedNext = null;
    beside = tab = null;
    _there = false;
    _size = Size.zero;
    _wanted = true;
    _stay = false;
    coming.value = null;
    repeat = false;
    from = to = null;
    holding = null;
    held = false;
    quality = null;
    tries = 0;
    _jump = null;
    offer.value = null;
    _skipped.clear();
    _calledIt = false;
    _hung = _well = _dark = 0;
    _knownGood = false;
    shown = show || shown;
    loading = true;
    speed = (set.perChannel ? lib.habits[v.channelId]?.speed : null) ?? set.speed;
    lib.queue.removeWhere((x) => x.id == v.id);
    if (!v.short) lib.openTab(v);
    lib.setDirtyQueue();
    final s = lib.seen[v.id];
    final start = _start =
        at ?? (set.resume && s != null && !s.done && !v.live && s.pos > 10 ? max(0.0, s.pos - 2) : 0.0);
    notifyListeners();
    await engine?.pause();
    if (turn != _turn) return;

    unawaited(_around(v, turn));
    await _play(v, start, turn);
  }

  Engine _engine(Video v) {
    final want = makeEngine(v);
    if (!identical(want, engine)) {
      final old = engine;
      old?.at.removeListener(_tick);
      old?.playing.removeListener(_changed);
      old?.size.removeListener(_changed);
      old?.waiting.removeListener(_changed);
      old?.sideways.removeListener(_changed);
      old?.small.removeListener(_changed);
      old?.fastest.removeListener(_capped);
      unawaited(old?.close());
      engine = want;
      want.at.addListener(_tick);
      want.playing.addListener(_changed);
      want.size.addListener(_changed);
      want.waiting.addListener(_changed);
      want.sideways.addListener(_changed);
      want.small.addListener(_changed);
      want.fastest.addListener(_capped);
      want.onEnd = _ended;
      want.onError = _broke;
      want.onAsk = _asked;
      unawaited(want.choices(background: set.background, pip: set.pip, jump: set.jump));
    }
    _clock ??= Timer.periodic(const Duration(seconds: 1), (_) => _second());
    return want;
  }

  void _changed() {
    // While it opens, the player begins as it was told. That is nobody's wish.
    if (playing && !loading) _wanted = true;
    if (_there && !(engine?.size.value.isEmpty ?? true)) _size = engine!.size.value;
    notifyListeners();
  }

  Future<int> _height() async => quality ?? ((await engine?.onWifi() ?? true) ? set.quality : set.qualityMobile);

  Future<void> _play(Video v, double start, int turn, {bool play = true}) async {
    _start = start;
    try {
      final e = _engine(v);
      final saved = lib.saved[v.id];
      final Source src;
      if (v.file case final f?) {
        final now = await stillAt(f);
        if (turn != _turn) return;
        src = Source(url: now, start: start, rate: speed, play: play);
        unawaited(_ownCaptions(now, turn));
      } else if (saved != null && saved.done && (saved.folder || saved.sound != null)) {
        lines = await saver.words(v.id);
        _written = chaptersIn(saved.text);
        if (saved.folder) {
          src = Source(url: '${await hls.openFolder(saver.folder(v.id))}', start: start, rate: speed, play: play);
        } else if (e.wantsOne) {
          final u = await hls.open(saved.picture, saved.sound!);
          if (u == null) throw const Failure('The saved file is damaged. Delete it and save it again.');
          final p = saved.picture?.url, a = saved.sound!.url;
          src = Source(
            url: '$u',
            start: start,
            rate: speed,
            play: play,
            files: p == null ? null : () async => (picture: p, sound: a),
          );
        } else {
          src = Source(
            url: (saved.picture ?? saved.sound!).url,
            sound: saved.picture == null ? null : saved.sound!.url,
            start: start,
            rate: speed,
            play: play,
          );
        }
      } else {
        Source? found;
        Stream? spare;
        for (var n = 0; found == null; n++) {
          final st = await resolver.resolve(v.id);
          if (turn != _turn) return;
          stream = st;
          if (!st.live) _written = chaptersIn(st.text);
          video = v = _fuller(v, st.video);
          if (st.hls != null) spare ??= st;
          try {
            found = await _source(st, e, start, play);
          } on Failure catch (f) {
            if (turn != _turn) return;
            if (f.kind == Trouble.offline || st.live || e.wantsOne) rethrow;
            // YouTube refuses this file to this client. Another one may have it, and at last there is the list of small parts.
            resolver.refused(st);
            if (n < 2) continue;
            if (spare == null) rethrow;
            stream = spare;
            found = await _list(spare, start, play);
          }
        }
        src = found;
        lib.renew(v);
        unawaited(_captions(turn));
      }
      if (turn != _turn) return;
      _early = null;
      _there = true;
      await e.open(src);
      if (turn != _turn) return;
      await e.listen(listening);
      await e.fill(fill);
      await e.volume(_loud);
      final to = _jump;
      _jump = null;
      if (to != null) await e.seek(to);
      if (!_wanted) await e.pause();
      if (turn != _turn) return;
      loading = false;
      failure = null;
      _from = stream == null ? null : to ?? start;
      final early = _early;
      _still = 0;
      _started ??= DateTime.now();
      lib.watched(v, start, 0, quiet: false);
      unawaited(_tellSystem(v, turn));
      notifyListeners();
      if (early != null) _broke(early);
    } on Failure catch (f) {
      if (turn != _turn) return;
      loading = false;
      failure = f;
      notifyListeners();
    } on Object catch (x) {
      if (turn != _turn) return;
      loading = false;
      failure = Failure('This video does not want to play.', why: '$x');
      notifyListeners();
    }
  }

  /// What the list already knew and what the player says, put together.
  static Video _fuller(Video a, Video b) => b.copyWith(
    title: a.unnamed ? b.title : a.title,
    avatar: a.avatar,
    at: a.at,
    short: a.short,
    live: b.live,
    channel: b.channel.isEmpty ? a.channel : b.channel,
  );

  Future<Source> _source(Stream st, Engine e, double start, bool play) async {
    final h = await _height();
    final tall = st.formats.any((f) => f.isVideo && f.height > f.width);
    final wide = (h * 16 / 9).ceil();
    final sound = pickSound(st.formats, codecs: e.wantsOne ? const ['mp4a'] : const ['opus', 'mp4a']);
    final language = sound?.lang ?? '';
    final picture = pickPicture(st.formats, h, codecs: e.codecs, hdr: set.hdr);
    final files = st.live || picture == null || sound == null || !picture.mime.contains('mp4')
        ? null
        : () async {
            final v = _feed(st, picture), a = _feed(st, sound);
            await Future.wait([v.begin(), a.begin()]);
            return (picture: '${await hls.feed(v)}', sound: '${await hls.feed(a)}');
          };
    Source one(String url) => Source(
      url: url,
      headers: {if (st.agent.isNotEmpty) 'User-Agent': st.agent},
      start: st.live ? 0 : start,
      rate: speed,
      play: play,
      language: set.original ? language : '',
      width: tall ? h : wide,
      height: tall ? wide : h,
      live: st.live,
      files: files,
    );
    if (st.live) {
      if (st.hls == null) throw const Failure('This stream does not want to play.');
      return e.wantsOne ? one(st.hls!) : _list(st, 0, play);
    }
    if (e.wantsOne) {
      // YouTube's own list adapts to the internet, so it is the first choice. A quality chosen by hand is played exactly.
      final exact = quality != null && picture != null && rung(picture.width, picture.height) == quality;
      if (st.hls != null && !exact && tries < 2) return one(st.hls!);
      if (picture != null && sound != null) {
        final u = await hls.open(picture, sound, agent: st.agent);
        if (u != null) return Source(url: '$u', start: start, rate: speed, play: play, files: files);
      }
      return one(st.hls ?? (throw const Failure('This video does not want to play.')));
    }
    if (picture != null && sound != null) {
      if (tries > 1 && st.hls != null) return _list(st, start, play);
      final v = _feed(st, picture), a = _feed(st, sound);
      await Future.wait([v.begin(), a.begin()]);
      return Source(url: '${await hls.feed(v)}', sound: '${await hls.feed(a)}', start: start, rate: speed, play: play);
    }
    if (st.hls == null) throw const Failure('This video does not want to play.');
    return _list(st, start, play);
  }

  /// YouTube's own list of small parts, for a player on a computer or Android. Live streams have nothing else.
  Future<Source> _list(Stream st, double start, bool play) async {
    final r = await hls.web.send('GET', Uri.parse(st.hls!), headers: {if (st.agent.isNotEmpty) 'User-Agent': st.agent});
    if (r.statusCode != 200) throw Failure('YouTube broke it off.', why: 'list ${r.statusCode}');
    final pick = pickHls(utf8.decode(r.bodyBytes), await _height());
    Future<String> to(String u, {bool sound = false}) async => '${await hls.relay(u, agent: st.agent, sound: sound)}';
    return Source(
      url: await to(pick?.picture ?? st.hls!),
      sound: pick?.sound == null ? null : await to(pick!.sound!, sound: true),
      start: st.live ? 0 : start,
      rate: speed,
      play: play,
      live: st.live,
    );
  }

  Feed _feed(Stream st, Format f) => Feed(
    hls.web,
    f.url,
    agent: st.agent,
    size: f.bytes,
    mime: f.mime,
    // The same file from the next client. It has to be the very same one, byte for byte: the player is in the middle of it.
    renew: () async {
      resolver.refused(st);
      final again = await resolver.resolve(st.video.id);
      final same = again.formats.where((x) => x.itag == f.itag && x.bytes == f.bytes && x.lang == f.lang).firstOrNull;
      return same == null ? null : (url: same.url, agent: again.agent);
    },
  );

  Future<void> _around(Video v, int turn) async {
    if (v.mine) return;
    Future<void> get<T>(Future<T> Function() f, void Function(T) put, [void Function(Failure)? lost]) async {
      try {
        final r = await f();
        if (turn != _turn) return;
        put(r);
        notifyListeners();
      } on Object catch (e) {
        // The video plays without it.
        if (turn != _turn || lost == null) return;
        lost(e is Failure ? e : Failure('That did not work.', why: '$e'));
        notifyListeners();
      }
    }

    await Future.wait([
      get(() => yt.about(v.id), (a) {
        about = a;
        _relatedNext = a.relatedNext;
        final x = a.video, now = video!;
        video = now.copyWith(
          title: now.unnamed && x.title.isNotEmpty ? x.title : null,
          channel: now.channel.isEmpty ? x.channel : null,
          channelId: x.channelId,
          avatar: x.avatar,
          views: x.views,
          at: x.at,
        );
        if (a.ai && x.channelId != null && lib.aiChannels.add(x.channelId!)) lib.save();
        if (speed == set.speed && set.perChannel) {
          final s = lib.habits[x.channelId]?.speed;
          if (s != null) setSpeed(s, keep: false);
        }
      }, (f) => aboutFailure = f),
      if (set.sponsorBlock && !v.live) get(() => SponsorBlock(web).parts(v.id), (p) => parts = p),
      if (set.dislikes) get(() => loadVotes(web, v.id), (x) => votes = x),
    ]);
  }

  /// Once more, when it did not come the first time.
  void askAround() {
    final v = video;
    if (v == null || about != null) return;
    aboutFailure = null;
    notifyListeners();
    unawaited(_around(v, _turn));
  }

  Future<void> _tellSystem(Video v, int turn) async {
    final e = engine;
    if (e == null) return;
    await e.describe(title: rules.title(v), channel: v.channel, picture: v.thumbBig, live: v.live);
    await _aroundButtons();
    if (v.mine) return;
    try {
      // Mostly the list has loaded it already.
      final b = await pictures.get(v.thumbBig).catchError((_) => pictures.get(v.thumb));
      if (turn == _turn)
        await e.describe(title: rules.title(v), channel: v.channel, picture: v.thumbBig, bytes: b, live: v.live);
    } on Object {
      // Without a picture then.
    }
  }

  (Engine, bool, bool)? _told;
  Future<void> _aroundButtons() async {
    final e = engine;
    if (e == null || video == null) return;
    final now = (e, lib.queue.isNotEmpty, before.isNotEmpty);
    if (now == _told) return;
    _told = now;
    await e.around(next: now.$2, previous: now.$3);
  }

  // Captions

  Future<void> _captions(int turn) async {
    final v = video, st = stream;
    if (v == null || st == null || st.captions.isEmpty) return;
    // The text beside the video wants them too, so they are loaded even when nothing is written over the picture.
    final all = st.captions;
    int worth(Caption c) => (c.lang.split('-').first == set.captionLang ? 4 : 0) + (c.auto ? 0 : 2) + (c.auto ? 1 : 0);
    final spoken = all.where((c) => c.auto).firstOrNull;
    final best = ([...all]..sort((a, b) => worth(b) - worth(a))).first;
    final pick = best.lang.split('-').first == set.captionLang
        ? best
        : all.where((c) => !c.auto && c.lang == spoken?.lang).firstOrNull ?? spoken ?? best;
    final own = pick.lang.split('-').first == set.captionLang;
    await useCaption(pick, turn: turn, into: set.captionInto && !own ? set.captionLang : null);
  }

  Future<void> useCaption(Caption? c, {int? turn, String? into}) async {
    turn ??= _turn;
    caption = c;
    captionInto = c == null ? null : into;
    if (c == null) {
      lines = const [];
      notifyListeners();
      return;
    }
    try {
      final l = await loadCaption(web, c, into: into, agent: stream?.agent ?? '');
      if (turn != _turn || caption != c || captionInto != into) return;
      if (l.isEmpty && into != null) {
        if (captionsOn) say('YouTube did not translate them.');
        return await useCaption(c, turn: turn);
      }
      lines = l;
      notifyListeners();
    } on Failure {
      // Plays without.
    }
  }

  Future<void> _ownCaptions(String path, int turn) async {
    final base = path.replaceFirst(RegExp(r'\.[^./\\]+$'), '');
    for (final end in ['.srt', '.vtt', '.${set.captionLang}.srt', '.${set.captionLang}.vtt']) {
      final f = File('$base$end');
      if (!f.existsSync()) continue;
      final l = readCaption(await f.readAsString().catchError((_) => ''));
      if (turn == _turn && l.isNotEmpty) {
        lines = l;
        notifyListeners();
      }
      return;
    }
  }

  bool get captionsOn => (set.perChannel ? lib.habits[video?.channelId]?.captions : null) ?? set.captions;

  void toggleCaptions() {
    final on = !captionsOn;
    final id = video?.channelId;
    if (set.perChannel && id != null) {
      (lib.habits[id] ??= Habit()).captions = on;
      lib.save();
    } else {
      lib.set((s) => s.captions = on);
    }
    if (on && lines.isEmpty) say('This video has no captions.');
    notifyListeners();
  }

  // Moving

  void toggle() => playing ? pause() : play();

  void play() {
    if (failure != null) {
      unawaited(again());
      return;
    }
    _wanted = true;
    if (length > 0 && at >= length - 0.5) seek(0);
    unawaited(engine?.play());
  }

  void pause() {
    _wanted = false;
    unawaited(engine?.pause());
    _save();
    lib.settle();
  }

  void seek(double to, {bool exact = true}) {
    final t = to.clamp(0.0, max(0.0, (length > 0 ? length : to) - 0.2)).toDouble();
    // Going into a part on purpose means wanting to see it.
    for (final p in parts) {
      if (t >= p.start && t < p.end - 1) {
        _skipped.add(p);
      } else if (t < p.start) {
        _skipped.remove(p);
      }
    }
    offer.value = null;
    if (length - t > _soon) coming.value = null;
    if (loading) {
      _jump = _start = t;
      if (_there) engine?.at.value = t;
    } else {
      unawaited(engine?.seek(t, exact: exact));
    }
    notifyListeners();
  }

  void jump(double by) => seek(at + by);

  /// To the start of the next chapter, or of this one, or of the one before.
  bool toChapter(int by) {
    final c = chapters;
    if (c.length < 2) return false;
    final i = c.lastIndexWhere((x) => x.start <= at + 0.05);
    final n = by < 0 && at - c[max(i, 0)].start > 3 ? i : i + by;
    if (n < 0 || n >= c.length) return false;
    seek(c[n].start);
    say(c[n].title);
    return true;
  }

  // Speed

  void setSpeed(double s, {bool keep = true}) {
    speed = (s * 100).roundToDouble() / 100;
    speed = speed.clamp(0.25, fastest).toDouble();
    unawaited(engine?.rate(now));
    final id = video?.channelId;
    if (keep && set.perChannel && id != null) {
      (lib.habits[id] ??= Habit()).speed = speed == set.speed ? null : speed;
      lib.save();
    }
    notifyListeners();
  }

  double get fastest => engine?.fastest.value ?? 4;

  /// The player found out that this video can't go that fast here.
  void _capped() {
    final top = fastest;
    if (now <= top) return;
    if (holding != null) {
      holding = top;
    } else {
      speed = top;
    }
    unawaited(engine?.rate(now));
    say('This video goes up to ${top.toStringAsFixed(top == top.roundToDouble() ? 0 : 2)}×.');
    notifyListeners();
  }

  /// A finger rests on the video.
  void hold(double s) {
    if (video?.live ?? true) return;
    holding = s.clamp(0.25, fastest).toDouble();
    unawaited(engine?.rate(holding!));
    if (!playing) unawaited(engine?.play());
    notifyListeners();
  }

  /// The finger slid up: the speed stays after letting go.
  void keepHold() {
    if (holding == null || held) return;
    held = true;
    notifyListeners();
  }

  /// The finger let go, or slid down again.
  void release({bool unlock = false}) {
    if (holding == null || (held && !unlock)) return;
    held = false;
    holding = null;
    unawaited(engine?.rate(speed));
    notifyListeners();
  }

  // Quality, sound, size

  Future<void> setQuality(int? h) async {
    final v = video, st = stream, e = engine;
    if (v == null || st == null || e == null || h == quality) return;
    final old = quality, turn = _turn;
    quality = h;
    notifyListeners();
    try {
      final src = await _source(st, e, at, playing);
      if (turn != _turn || quality != h) return;
      await e.open(src.from(at, play: playing));
      if (turn == _turn) await e.listen(listening);
    } on Object catch (x) {
      debugPrint('quality: $x');
      if (turn != _turn || quality != h) return;
      quality = old;
      say(x is Failure && x.kind == Trouble.offline ? x.say : 'This quality does not work here.');
      notifyListeners();
    }
  }

  /// As loud as the person wants it, less what this video is louder than others.
  double get _loud {
    final l = set.even ? stream?.loudness ?? (stream == null ? lib.saved[video?.id]?.loudness : null) ?? 0 : 0;
    return l > 0 ? set.level * pow(10, -l / 20) : set.level;
  }

  void setLevel(double l) {
    lib.set((s) => s.level = l);
    unawaited(engine?.volume(_loud));
  }

  void setListening(bool on) {
    listening = on;
    unawaited(engine?.listen(on));
    notifyListeners();
  }

  void setFill(bool on) {
    fill = on;
    unawaited(engine?.fill(on));
    notifyListeners();
  }

  void setFull(bool on) {
    full = on;
    if (!on) {
      locked = false;
      beside = null;
    }
    notifyListeners();
  }

  /// Opens something beside the video on the whole screen, and shows it below the video on its page.
  void lookAt(Beside b) {
    if (full) {
      beside = b;
    } else {
      tab = b;
      look.value++;
    }
    notifyListeners();
  }

  void closeBeside() {
    beside = null;
    notifyListeners();
  }

  void setLocked(bool on) {
    locked = on;
    if (on) beside = null;
    notifyListeners();
  }

  void show(bool on) {
    shown = on;
    if (!on) {
      full = false;
      locked = false;
      beside = null;
    }
    notifyListeners();
  }

  void setRepeat(bool on) {
    repeat = on;
    from = to = null;
    notifyListeners();
  }

  /// First tap: from here. Second tap: to here. Third tap: the whole video again.
  void markRepeat() {
    if (from == null) {
      from = at;
      say('Repeats from ${clock(at)}. Tap again where it should end.');
    } else if (to == null && at > from! + 1) {
      to = at;
      say('Repeats ${clock(from!)} to ${clock(to!)}.');
      seek(from!);
    } else {
      from = to = null;
    }
    notifyListeners();
  }

  void setSleep(Sleep s, {int minutes = 0}) {
    sleep = s;
    sleepAt = s == Sleep.time ? DateTime.now().add(Duration(minutes: minutes)) : null;
    notifyListeners();
  }

  // Notes

  void say(String text, {String? action, void Function()? run}) {
    note.value = Note(text, action: action, run: run);
    _noteTimer?.cancel();
    _noteTimer = Timer(Duration(seconds: action == null ? 3 : 5), () => note.value = null);
  }

  // What happens by itself

  void _tick() {
    final t = at, e = engine;
    if (e == null || !e.playing.value) return;
    if (from != null && to != null && t >= to!) {
      seek(from!);
      return;
    }
    if (parts.isNotEmpty && set.sponsorBlock) _checkParts(t);
    final v = video;
    if (v == null) return;
    final left = length - t;
    if (v.live || length < 30 || left > 25) return;
    final n = goesOn ? upNext : null;
    // It is prepared shortly before it is needed, and only then.
    if (left > 5 && n != null && !n.mine && !(lib.saved[n.id]?.done ?? false) && !_calledIt) {
      _calledIt = true;
      unawaited(resolver.resolve(n.id).then((_) {}, onError: (_) {}));
    }
    final now = left <= _soon && left > 0 ? n : null;
    if (coming.value?.id != now?.id) coming.value = now;
  }

  /// Something may follow by itself when this one is over.
  bool get goesOn => !_stay && !repeat && from == null && sleep != Sleep.end;

  /// Nothing follows after this one.
  void stay() {
    _stay = true;
    coming.value = null;
  }

  void _checkParts(double t) {
    Part? ask;
    for (final p in parts) {
      if (t < p.start || t >= p.end - 0.3) continue;
      final what = set.parts[p.kind] ?? PartDo.off;
      if (what == PartDo.off || _skipped.contains(p)) continue;
      if (what == PartDo.ask) {
        ask = p;
        continue;
      }
      skip(p);
      return;
    }
    if (offer.value != ask) offer.value = ask;
  }

  void skip(Part p) {
    final back = max(p.start, at);
    _skipped.add(p);
    offer.value = null;
    // Parts can follow each other without a gap. They are one jump then.
    var end = p.end;
    for (final q in parts) {
      if (q.start <= end + 0.5 && q.end > end && set.parts[q.kind] == PartDo.skip) {
        end = q.end;
        _skipped.add(q);
      }
    }
    final s = (end - back).round();
    lib.skippedSeconds += s;
    if (length > 0 && end >= length - 1) {
      _ended();
      return;
    }
    unawaited(engine?.seek(end));
    say(
      'Skipped ${p.kind == PartKind.sponsor ? '$s seconds of sponsor' : p.kind.said}.',
      action: 'Watch it',
      run: () => seek(back),
    );
  }

  /// A player that neither begins nor says why would let the circle turn for ever.
  void _begun() {
    final from = _from;
    if (from == null || loading || failure != null) return;
    if ((at - from).abs() > 0.3) {
      _from = null;
    } else if (playing && ++_still >= 20) {
      _from = null;
      _broke('nothing came in $_still seconds');
    }
  }

  /// Whatever goes wrong on the way, nobody should have to press play again.
  void _keepOn() {
    if (loading) return;
    if (failure?.kind == Trouble.offline) {
      final v = video, turn = _turn;
      if (v == null || v.mine || ++_dark % 5 != 0) return;
      unawaited(
        resolver.resolve(v.id).then((_) {
          if (turn == _turn && failure?.kind == Trouble.offline) unawaited(again(play: _wanted));
        }, onError: (_) {}),
      );
      return;
    }
    if (failure != null) {
      if (_knownGood && ++_dark % 15 == 0) unawaited(again(play: _wanted));
      return;
    }
    _dark = 0;
    if (!playing || _from != null) return;
    if (!(engine?.waiting.value ?? false)) {
      _hung = 0;
      // It has recovered, so the ways that failed long ago count no more.
      if (++_well >= 5) _knownGood = true;
      if (_well >= 30) tries = 0;
      return;
    }
    _well = 0;
    if (++_hung < 20) return;
    _hung = 0;
    // A slow internet is no reason to give up. After the last way comes the first again.
    if (tries >= 3) tries = 0;
    _broke('nothing came for 20 seconds');
  }

  void _second() {
    _begun();
    _keepOn();
    if (sleep == Sleep.time && DateTime.now().isAfter(sleepAt!)) {
      setSleep(Sleep.off);
      pause();
      say('Good night.');
    }
    final v = video;
    if (!playing || v == null) return;
    _sinceSave++;
    if (_sinceSave >= 5) _save();
    final every = set.breakEvery;
    if (every != null && _started != null && DateTime.now().difference(_started!).inMinutes >= every) {
      _started = DateTime.now();
      pause();
      say('Time for a short break. $every minutes are over.', action: 'Go on', run: play);
    }
    final limit = set.dayLimit;
    // Once a day. Whoever goes on then has decided.
    final which = '${Library.day(DateTime.now())} $limit';
    if (limit != null && lib.today >= limit * 60 && _limitSaid != which) {
      _limitSaid = which;
      // It was over long before yfvp was opened: then it was said already.
      if (lib.today - 30 < limit * 60) {
        pause();
        say('That was your $limit minutes for today.', action: 'Go on', run: play);
      }
    }
  }

  void _save() {
    final v = video;
    if (v == null || engine == null || loading || _sinceSave == 0) return;
    lib.watched(v.copyWith(seconds: v.seconds ?? (length > 0 && !v.live ? length.round() : null)), at, _sinceSave);
    _sinceSave = 0;
    if (set.tellWatched && account.signedIn && !v.mine && !v.live && at > 30 && at - _lastTold > 60) {
      _lastTold = at;
      unawaited(account.watched(v.id, seconds: at, length: length).catchError((_) {}));
    }
  }

  void _ended() {
    _save();
    if (repeat) {
      seek(0);
      unawaited(engine?.play());
      return;
    }
    if (sleep == Sleep.end) {
      setSleep(Sleep.off);
      unawaited(engine?.pause());
      return;
    }
    if (_stay || !next(byItself: true)) {
      unawaited(engine?.pause());
      lib.settle();
    }
  }

  Video? get upNext {
    if (lib.queue.isNotEmpty) return lib.queue.first;
    if (!set.nextByItself) return null;
    return rules.sift(related).show.where((v) => !(lib.seen[v.id]?.done ?? false) && !v.live).firstOrNull;
  }

  bool next({bool byItself = false}) {
    final v = byItself ? upNext : lib.queue.firstOrNull ?? rules.sift(related).show.firstOrNull;
    if (v == null) return false;
    _lastTold = 0;
    unawaited(open(v, show: false));
    return true;
  }

  bool previous() {
    if (at > 5 && !(video?.live ?? false)) {
      seek(0);
      return true;
    }
    if (before.isEmpty) return false;
    final v = before.removeLast(), now = video;
    unawaited(open(v, show: false).then((_) => before.removeWhere((x) => x.id == now?.id)));
    return true;
  }

  /// The address stopped working. There are three ways to a video, and each is tried from where the last one stopped.
  void _broke(String why) {
    final v = video, st = stream;
    debugPrint('player: $why');
    if (loading) _early ??= why;
    if (v == null || loading) return;
    if (v.mine || st == null) {
      failure = Failure('This file does not want to play.', why: why);
      notifyListeners();
      return;
    }
    tries++;
    resolver.refused(st);
    if (tries > 3) {
      failure = Failure('This video does not want to play.', why: why);
      notifyListeners();
      return;
    }
    loading = true;
    notifyListeners();
    unawaited(_play(v, at, _turn, play: _wanted));
  }

  Future<void> again({bool play = true}) async {
    final v = video;
    if (v == null) return;
    failure = null;
    loading = true;
    tries = 0;
    if (about == null) askAround();
    notifyListeners();
    await _play(v, at, _turn, play: play);
  }

  void _asked(Ask a, double to) {
    switch (a) {
      case Ask.play:
        play();
      case Ask.pause:
        pause();
      case Ask.toggle:
        toggle();
      case Ask.next:
        next();
      case Ask.previous:
        previous();
      case Ask.forward:
        jump(set.jump.toDouble());
      case Ask.back:
        jump(-set.jump.toDouble());
      case Ask.seek:
        seek(to);
      case Ask.show:
        show(true);
      case Ask.close:
        close();
    }
  }

  /// The choices changed, and the system has to know.
  void choicesChanged() {
    unawaited(engine?.choices(background: set.background, pip: set.pip, jump: set.jump));
    unawaited(engine?.volume(_loud));
  }

  /// All of yfvp is one small window over the others now.
  bool get tiny => (engine?.small.value ?? false) && (engine?.smallIsAll ?? false);

  void close() {
    if (tiny) unawaited(engine?.setSmall(false));
    _save();
    lib.settle();
    _turn++;
    video = null;
    stream = null;
    about = null;
    aboutFailure = null;
    failure = null;
    loading = false;
    parts = const [];
    lines = const [];
    _more.clear();
    _relatedNext = null;
    beside = tab = null;
    quality = null;
    repeat = false;
    from = to = null;
    offer.value = null;
    coming.value = null;
    // A timer for a video that is gone would only surprise later.
    sleep = Sleep.off;
    sleepAt = null;
    _told = null;
    _there = false;
    _start = 0;
    shown = false;
    full = false;
    locked = false;
    listening = false;
    held = false;
    holding = null;
    _started = null;
    unawaited(engine?.close());
    notifyListeners();
  }

  /// How large the video is. Empty until it is known, also while the player still holds the one before.
  Size get size {
    final s = _there ? engine?.size.value ?? Size.zero : Size.zero;
    // With another quality the player begins again, but the shape stays.
    return s.isEmpty ? _size : s;
  }

  Size _size = Size.zero;

  @override
  void dispose() {
    lib.removeListener(_aroundButtons);
    // What is still on its way has nobody to tell any more.
    _turn++;
    _clock?.cancel();
    _noteTimer?.cancel();
    super.dispose();
  }
}
