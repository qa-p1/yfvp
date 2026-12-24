import 'package:flutter/foundation.dart';

/// Who the app talks to. Everything goes through here, so the page "Check it yourself" can show all of it.
enum Friend {
  youtube('YouTube', 'Lists, pictures and the videos you play'),
  google('Google', 'Only if you sign in, to keep you signed in'),
  sponsorBlock('SponsorBlock', 'Asks where sponsors are. Sends 4 letters of a scrambled code, not the video'),
  dislikes('Return YouTube Dislike', 'Asks for the dislikes. Sends which video'),
  github('GitHub', 'Looks for a new version. Sends nothing about you'),
  other('Other addresses', 'Links and files you opened yourself');

  const Friend(this.title, this.what);
  final String title;
  final String what;

  static Friend of(Uri u) {
    final h = u.host.toLowerCase();
    bool on(String d) => h == d || h.endsWith('.$d');
    if (u.path.startsWith('/o/oauth2') || on('accounts.google.com')) return google;
    if (on('youtube.com') ||
        on('youtubei.googleapis.com') ||
        on('googlevideo.com') ||
        on('ytimg.com') ||
        on('ggpht.com') ||
        on('googleusercontent.com') ||
        on('youtube-nocookie.com')) {
      return youtube;
    }
    if (on('sponsor.ajay.app')) return sponsorBlock;
    if (on('returnyoutubedislikeapi.com')) return dislikes;
    if (on('github.com') || on('githubusercontent.com')) return github;
    return other;
  }
}

/// Counts since the app was opened. It is never written down and never sent.
class NetLog extends ChangeNotifier {
  final since = DateTime.now();
  final counts = <Friend, int>{};
  final last = <({DateTime at, String host, String path})>[];

  void add(Uri u) {
    final f = Friend.of(u);
    counts[f] = (counts[f] ?? 0) + 1;
    last.insert(0, (at: DateTime.now(), host: u.host, path: u.path));
    if (last.length > 200) last.removeLast();
    notifyListeners();
  }
}
