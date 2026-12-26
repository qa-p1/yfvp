import '../core/json.dart';

/// One video in a list. What a list does not say stays null.
class Video {
  const Video({
    required this.id,
    required this.title,
    this.channel = '',
    this.channelId,
    this.avatar,
    this.seconds,
    this.views,
    this.at,
    this.atText,
    this.live = false,
    this.soon = false,
    this.short = false,
    this.members = false,
    this.file,
    this.tall,
  });

  final String id;
  final String title;
  final String channel;
  final String? channelId;
  final String? avatar;
  final int? seconds;
  final int? views;
  final DateTime? at;

  /// As YouTube wrote it, for what is not in the past: `Premieres 12/24/26`.
  final String? atText;
  final bool live;
  final bool soon;
  final bool short;
  final bool members;

  /// The path of the person's own file. Such a video has nothing to do with YouTube.
  final String? file;

  /// The upright picture of a Short, in the size a list needs.
  final String? tall;

  bool get mine => file != null;

  /// It came as a bare link, and nobody said yet what it is called. Earlier versions kept the word itself.
  bool get unnamed => title.isEmpty || title == 'Video';
  String get thumb => 'https://i.ytimg.com/vi/$id/mqdefault.jpg';

  /// Shorts have an upright one.
  String get thumbTall => tall ?? 'https://i.ytimg.com/vi/$id/oar2.jpg';
  String get thumbBig => 'https://i.ytimg.com/vi/$id/hq720.jpg';
  Uri link([num at = 0]) => Uri.parse('https://youtu.be/$id${at >= 1 ? '?t=${at.floor()}' : ''}');

  Video copyWith({
    String? channel,
    String? channelId,
    String? avatar,
    int? seconds,
    int? views,
    DateTime? at,
    String? title,
    bool? short,
    bool? live,
  }) => Video(
    id: id,
    title: title ?? this.title,
    channel: channel ?? this.channel,
    channelId: channelId ?? this.channelId,
    avatar: avatar ?? this.avatar,
    seconds: seconds ?? this.seconds,
    views: views ?? this.views,
    at: at ?? this.at,
    atText: atText,
    live: live ?? this.live,
    soon: soon,
    short: short ?? this.short,
    members: members,
    file: file,
    tall: tall,
  );

  J toJson() => {
    'id': id,
    'title': title,
    if (channel.isNotEmpty) 'channel': channel,
    'channelId': ?channelId,
    'avatar': ?avatar,
    'seconds': ?seconds,
    'views': ?views,
    if (at != null) 'at': at!.millisecondsSinceEpoch,
    if (live) 'live': true,
    if (short) 'short': true,
    if (members) 'members': true,
    'file': ?file,
  };

  static Video? fromJson(Object? o) {
    final m = asMap(o);
    if (m == null || m['id'] is! String || m['title'] is! String) return null;
    final at = asInt(m['at']);
    return Video(
      id: m['id']! as String,
      title: m['title']! as String,
      channel: asStr(m['channel']) ?? '',
      channelId: asStr(m['channelId']),
      avatar: asStr(m['avatar']),
      seconds: asInt(m['seconds']),
      views: asInt(m['views']),
      at: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
      live: m['live'] == true,
      short: m['short'] == true,
      members: m['members'] == true,
      file: asStr(m['file']),
    );
  }
}

class Channel {
  const Channel({
    required this.id,
    required this.name,
    this.avatar,
    this.handle,
    this.followers,
    this.about = '',
    this.banner,
    this.videos,
  });

  final String id;
  final String name;
  final String? avatar;
  final String? handle;
  final int? followers;
  final String about;
  final String? banner;
  final int? videos;

  J toJson() => {'id': id, 'name': name, 'avatar': ?avatar, 'handle': ?handle, 'followers': ?followers};

  static Channel? fromJson(Object? o) {
    final m = asMap(o);
    if (m == null || m['id'] is! String || m['name'] is! String) return null;
    return Channel(
      id: m['id']! as String,
      name: m['name']! as String,
      avatar: asStr(m['avatar']),
      handle: asStr(m['handle']),
      followers: asInt(m['followers']),
    );
  }
}

class ListInfo {
  const ListInfo({required this.id, required this.title, this.channel = '', this.count, this.picture});
  final String id;
  final String title;
  final String channel;
  final int? count;

  /// The id of the video on its cover.
  final String? picture;
}

/// Videos, channels and playlists in the order YouTube gave them, and where to go on.
class Page {
  const Page({this.items = const [], this.next, this.shelves = const []});
  final List<Object> items;
  final String? next;

  /// The signed-in home feed comes in named rows. The names say why something is there.
  final List<({String title, List<Video> videos})> shelves;

  List<Video> get videos => items.whereType<Video>().toList();
}

class Chapter {
  const Chapter(this.start, this.title);
  final double start;
  final String title;
}

class Comment {
  const Comment({
    required this.id,
    required this.text,
    required this.by,
    this.avatar,
    this.likes,
    this.when = '',
    this.pinned = false,
    this.hearted = false,
    this.maker = false,
    this.replies = 0,
    this.repliesToken,
    this.channelId,
  });
  final String id;
  final String text;
  final String by;
  final String? avatar;
  final String? likes;
  final String when;
  final bool pinned;
  final bool hearted;

  /// Written by the channel itself.
  final bool maker;
  final int replies;
  final String? repliesToken;
  final String? channelId;
}

class CommentPage {
  const CommentPage(this.comments, this.next, {this.newestToken, this.count});
  final List<Comment> comments;
  final String? next;
  final String? newestToken;
  final String? count;
}

/// Everything around a video, from the page `next`.
class About {
  const About({
    required this.video,
    this.text = '',
    this.likes,
    this.chapters = const [],
    this.heat = const [],
    this.related = const [],
    this.relatedNext,
    this.commentsToken,
    this.commentCount,
    this.followers,
    this.ai = false,
  });
  final Video video;
  final String text;
  final int? likes;
  final List<Chapter> chapters;

  /// How often each part is watched, 0 to 1, evenly spaced over the video.
  final List<double> heat;
  final List<Video> related;
  final String? relatedNext;
  final String? commentsToken;
  final String? commentCount;
  final int? followers;

  /// YouTube says its sound or pictures were made or changed by AI.
  final bool ai;
}

class Caption {
  const Caption({required this.url, required this.name, required this.lang, this.auto = false});
  final String url;
  final String name;
  final String lang;

  /// Written by YouTube's machine, not by a person.
  final bool auto;
}

class Line {
  const Line(this.start, this.end, this.text);
  final double start;
  final double end;
  final String text;
}

/// One picture or sound file of a video.
class Format {
  const Format({
    required this.itag,
    required this.url,
    required this.mime,
    required this.codec,
    this.width = 0,
    this.height = 0,
    this.fps = 0,
    this.bitrate = 0,
    this.bytes,
    this.init,
    this.index,
    this.lang,
    this.trackName,
    this.original = true,
    this.drc = false,
    this.hdr = false,
  });
  final int itag;
  final String url;
  final String mime;
  final String codec;
  final int width;
  final int height;
  final int fps;
  final int bitrate;
  final int? bytes;
  final (int, int)? init;
  final (int, int)? index;
  final String? lang;
  final String? trackName;
  final bool original;
  final bool drc;
  final bool hdr;

  bool get isVideo => mime.startsWith('video/');
}

/// The small pictures shown while the finger slides along the timeline.
class Storyboard {
  const Storyboard({
    required this.url,
    required this.width,
    required this.height,
    required this.count,
    required this.cols,
    required this.rows,
    required this.every,
  });
  final String url;
  final int width;
  final int height;
  final int count;
  final int cols;
  final int rows;

  /// Seconds between two pictures.
  final double every;

  ({String url, int col, int row}) at(double seconds) {
    final n = (seconds / every).floor().clamp(0, count - 1);
    final per = cols * rows;
    return (url: url.replaceFirst(r'$M', '${n ~/ per}'), col: n % per % cols, row: n % per ~/ cols);
  }
}

/// What a player needs to start.
class Stream {
  const Stream({
    required this.video,
    required this.by,
    this.hls,
    this.formats = const [],
    this.captions = const [],
    this.storyboard,
    this.loudness,
    this.agent = '',
    this.live = false,
    this.text = '',
    required this.until,
  });
  final Video video;

  /// The client that answered, so a refused one can be tried last for a while.
  final String by;
  final String? hls;
  final List<Format> formats;
  final List<Caption> captions;
  final Storyboard? storyboard;
  final double? loudness;
  final String agent;
  final bool live;
  final String text;
  final DateTime until;

  List<int> get heights => ({
    for (final f in formats)
      if (f.isVideo) _rung(f),
  }.toList()..sort((a, b) => b - a));
  static int _rung(Format f) => rung(f.width, f.height);
}

/// 1080 for 1920×1080, for an upright 1080×1920 and for a wide 1920×800.
int rung(int w, int h) {
  final short = w < h ? w : h, long = w < h ? h : w;
  final n = long * 9 / 16 > short ? long * 9 / 16 : short.toDouble();
  const steps = [144, 240, 360, 480, 720, 1080, 1440, 2160, 4320];
  return steps.reduce((a, b) => (a - n).abs() <= (b - n).abs() ? a : b);
}
