/// Numbers and times, read and written the way a person does.
library;

/// `1:02:03`, `4:05` or `45` as seconds.
int? readClock(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^\s*(?:(\d+):)?(\d{1,3}):(\d{2})\s*$').firstMatch(s);
  if (m == null) return null;
  return (int.parse(m[1] ?? '0') * 60 + int.parse(m[2]!)) * 60 + int.parse(m[3]!);
}

String clock(num seconds) {
  final s = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
  final h = s ~/ 3600, m = s % 3600 ~/ 60, two = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$two' : '$m:$two';
}

/// `2.1m views`, `348K subscribers`, `1,234 watching`, `No views`.
int? readCount(String? s) {
  if (s == null) return null;
  if (RegExp(r'^\s*no\b', caseSensitive: false).hasMatch(s)) return 0;
  final m = RegExp(r'([\d.,]+)\s*([kmb]|thousand|million|billion)?\b', caseSensitive: false).firstMatch(s);
  if (m == null) return null;
  final unit = m[2]?.toLowerCase();
  final by = switch (unit?[0]) {
    'k' || 't' => 1000,
    'm' => 1000000,
    'b' => 1000000000,
    _ => 1,
  };
  final n = double.tryParse(m[1]!.replaceAll(',', ''));
  return n == null ? null : (n * by).round();
}

/// `1 video`, `16K videos`.
String many(int n, String one) => '${count(n)} $one${n == 1 ? '' : 's'}';

String views(int n) => many(n, 'view');

String count(int n) {
  String cut(double v, String unit) => '${v >= 100 ? v.floor() : (v * 10).floor() / 10}$unit'.replaceFirst('.0', '');
  if (n >= 1000000000) return cut(n / 1e9, 'B');
  if (n >= 1000000) return cut(n / 1e6, 'M');
  if (n >= 1000) return cut(n / 1e3, 'K');
  return '$n';
}

const _units = {
  'second': 1,
  'minute': 60,
  'hour': 3600,
  'day': 86400,
  'week': 604800,
  'month': 2629800,
  'year': 31557600,
};

/// `3 hours ago`, `Streamed 2 weeks ago`, also short: `3h ago`, `2mo ago`.
DateTime? readAgo(String? s, {DateTime? now}) {
  if (s == null) return null;
  final m = RegExp(
    r'(\d+)\s*(second|minute|hour|day|week|month|year|mo|s|m|h|d|w|y)s?\s+ago',
    caseSensitive: false,
  ).firstMatch(s);
  if (m == null) return null;
  final unit = m[2]!.toLowerCase();
  final long =
      const {'s': 'second', 'm': 'minute', 'h': 'hour', 'd': 'day', 'w': 'week', 'mo': 'month', 'y': 'year'}[unit] ??
      unit;
  return (now ?? DateTime.now()).subtract(Duration(seconds: int.parse(m[1]!) * _units[long]!));
}

String ago(DateTime at, {DateTime? now}) {
  final s = (now ?? DateTime.now()).difference(at).inSeconds;
  if (s < 60) return 'just now';
  var unit = 'minute';
  for (final e in _units.entries) {
    if (s >= e.value) unit = e.key;
  }
  final n = s ~/ _units[unit]!;
  return '$n $unit${n == 1 ? '' : 's'} ago';
}

/// `1 hour 20 minutes`, for totals.
String longTime(int seconds) {
  final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}

String size(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).round()} MB';
  return '${(bytes / 1024).ceil()} KB';
}

/// Shouting becomes speaking: `STOP doing THIS!!! 😱` is `Stop doing this`.
String calm(String title) {
  var t = title.replaceAll(
    RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}\u{20E3}]', unicode: true),
    '',
  );
  t = t
      .replaceAll(RegExp(r'\s*!{1,}(?=\s|$)'), '')
      .replaceAll(RegExp(r'\?{2,}'), '?')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  if (t.isEmpty) return title;
  final words = t.split(' ');
  bool shouts(String w) {
    final l = w.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
    return l.length > 1 && l == l.toUpperCase() && l != l.toLowerCase();
  }

  final loud = words.where(shouts).length;
  if (loud == 0) return t;
  // One or two short ones are names: NASA, BMW, UK. When half of the title shouts, nothing is a name.
  final all = loud * 2 >= words.length;
  final out = [
    for (final w in words)
      shouts(w) &&
              (all ||
                  w.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '').length > 4 ||
                  _small.contains(w.toLowerCase()))
          ? w.toLowerCase()
          : w,
  ];
  final s = out.join(' ');
  return s[0].toUpperCase() + s.substring(1);
}

const _small = {
  'this',
  'that',
  'stop',
  'not',
  'the',
  'and',
  'you',
  'your',
  'my',
  'is',
  'are',
  'was',
  'why',
  'how',
  'what',
  'who',
  'never',
  'all',
  'no',
  'yes',
  'so',
  'do',
  'did',
  'most',
  'best',
  'new',
  'now',
  'free',
  'big',
  'only',
  'from',
  'with',
  'just',
  'must',
  'will',
  'dont',
  "don't",
  'very',
  'ever',
  'too',
  'wild',
  'we',
  'he',
  'she',
  'they',
  'got',
  'get',
  'of',
  'in',
  'on',
  'to',
  'for',
};

/// Languages for captions, as they are called in English.
const languages = {
  'en': 'English',
  'hi': 'Hindi',
  'es': 'Spanish',
  'pt': 'Portuguese',
  'fr': 'French',
  'de': 'German',
  'ar': 'Arabic',
  'ru': 'Russian',
  'ja': 'Japanese',
  'ko': 'Korean',
  'id': 'Indonesian',
  'tr': 'Turkish',
  'it': 'Italian',
  'bn': 'Bangla',
  'ur': 'Urdu',
  'ta': 'Tamil',
  'te': 'Telugu',
  'pa': 'Punjabi',
  'mr': 'Marathi',
};
