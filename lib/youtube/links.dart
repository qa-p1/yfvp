/// What a pasted address leads to.
sealed class Goal {
  const Goal();

  static final _id = RegExp(r'^[\w-]{11}$');

  static Goal? of(String text) {
    final raw = RegExp(r'(?:https?://|www\.|m\.|youtu)\S+').firstMatch(text.trim())?[0];
    if (raw == null) return null;
    final u = Uri.tryParse(raw.startsWith('http') ? raw : 'https://$raw');
    if (u == null) return null;
    final host = u.host.toLowerCase().replaceFirst(RegExp(r'^(www|m|music)\.'), '');
    final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
    final at = _seconds(u.queryParameters['t'] ?? u.queryParameters['start'] ?? '');
    if (host == 'youtu.be') return seg.isNotEmpty && _id.hasMatch(seg.first) ? ToVideo(seg.first, at) : null;
    if (host != 'youtube.com' && host != 'youtube-nocookie.com') return null;
    final v = u.queryParameters['v'];
    if (v != null && _id.hasMatch(v)) return ToVideo(v, at);
    if (seg.length > 1 && const {'shorts', 'live', 'embed', 'v'}.contains(seg[0]) && _id.hasMatch(seg[1]))
      return ToVideo(seg[1], at);
    if (u.queryParameters['list'] case final l?) return ToList(l);
    if (seg.length > 1 && seg[0] == 'channel') return ToChannel(seg[1]);
    if (seg.isNotEmpty && (seg[0].startsWith('@') || (seg.length > 1 && const {'c', 'user'}.contains(seg[0]))))
      return ToName(seg[0].startsWith('@') ? seg[0] : '${seg[0]}/${seg[1]}');
    return null;
  }

  /// `90`, `90s`, `1h2m3s`.
  static double _seconds(String s) {
    if (double.tryParse(s) case final n?) return n;
    final m = RegExp(r'^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?$').firstMatch(s);
    int n(int i) => int.tryParse(m?[i] ?? '') ?? 0;
    return (n(1) * 3600 + n(2) * 60 + n(3)).toDouble();
  }
}

class ToVideo extends Goal {
  const ToVideo(this.id, this.at);
  final String id;
  final double at;
}

class ToList extends Goal {
  const ToList(this.id);
  final String id;
}

class ToChannel extends Goal {
  const ToChannel(this.id);
  final String id;
}

/// A channel by its name. YouTube has to be asked for its id.
class ToName extends Goal {
  const ToName(this.name);
  final String name;
}
