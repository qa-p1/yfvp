import '../core/say.dart';
import '../youtube/models.dart';
import 'library.dart';

/// Why a video is not shown. Every list says how many it left out and why, so nothing disappears in silence.
enum Hidden {
  shorts('Shorts', 'Short'),
  ai('made by AI'),
  members('members only'),
  watched('already watched'),
  live('live'),
  channel('from channels you hid'),
  word('with a word you hide');

  const Hidden(this.title, [this.one]);
  final String title;
  final String? one;
}

class Rules {
  Rules(this.lib);
  final Library lib;

  /// Who made a video whose list did not say so, when that is known by now.
  String? Function(Video v)? owner;

  Hidden? why(Video v, {bool inChannel = false}) {
    final s = lib.settings;
    if (v.mine) return null;
    if (s.noShorts && v.short) return Hidden.shorts;
    if (s.noMembers && v.members) return Hidden.members;
    if (s.noLive && v.live) return Hidden.live;
    if (_word(v.title) || (!inChannel && _word(v.channel))) return Hidden.word;
    if (inChannel) return null;
    final by = v.channelId ?? owner?.call(v);
    if (by != null && lib.blocked.any((c) => c.id == by)) return Hidden.channel;
    if (s.noAi && by != null && lib.aiChannels.contains(by)) return Hidden.ai;
    if (s.noWatched && (lib.seen[v.id]?.done ?? false)) return Hidden.watched;
    return null;
  }

  bool _word(String text) => lib.words.any((w) => has(text, w));

  /// A word matches whole words, whatever is large or small: `cat` does not hide "education".
  static bool has(String text, String word) {
    final w = word.trim();
    if (w.isEmpty) return false;
    return (_words[w] ??= RegExp(
      '(?<![\\p{L}\\p{N}])${RegExp.escape(w)}(?![\\p{L}\\p{N}])',
      caseSensitive: false,
      unicode: true,
    )).hasMatch(text);
  }

  static final _words = <String, RegExp>{};

  ({List<Video> show, Map<Hidden, int> hidden}) sift(Iterable<Video> all, {bool inChannel = false}) {
    final show = <Video>[], hidden = <Hidden, int>{};
    for (final v in all) {
      final w = why(v, inChannel: inChannel);
      w == null ? show.add(v) : hidden[w] = (hidden[w] ?? 0) + 1;
    }
    return (show: show, hidden: hidden);
  }

  String title(Video v) => v.title.isEmpty
      ? 'Video'
      : lib.settings.calmTitles && !v.mine
      ? calm(v.title)
      : v.title;

  static String say(Map<Hidden, int> h) =>
      h.entries.map((e) => '${e.value} ${e.value == 1 ? e.key.one ?? e.key.title : e.key.title}').join(', ');

  /// Comments that sell something or pretend to be somebody.
  static bool spam(Comment c) {
    if (c.maker || c.pinned) return false;
    final t = c.text.toLowerCase();
    if (RegExp(r'(?:whats?\s*app|telegram|t\.me/|wa\.me/)').hasMatch(t)) return true;
    if (RegExp(r'(?:\+|00)\d[\d\s().-]{8,}').hasMatch(t)) return true;
    const sell = [
      'my profile',
      'my channel is better',
      'sub4sub',
      'sub 4 sub',
      'free gift',
      'you won',
      'congratulations you',
      'crypto expert',
      'forex',
      'trading expert',
      'invest with',
      'financial advisor',
      'passive income',
    ];
    return sell.any(t.contains);
  }
}
