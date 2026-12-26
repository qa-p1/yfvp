import 'dart:convert';

import '../core/failure.dart';
import '../core/json.dart';
import 'links.dart';
import 'models.dart';
import 'parse.dart';
import 'tube.dart';

enum SearchFor { videos, channels, lists }

enum SearchOrder { best, newest, views }

enum SearchLength { any, short, medium, long }

enum SearchAge { any, today, week, month, year }

enum ChannelTab {
  videos('EgZ2aWRlb3PyBgQKAjoA'),
  live('EgdzdHJlYW1z8gYECgJ6AA=='),
  shorts('EgZzaG9ydHPyBgUKA5oBAA=='),
  lists('EglwbGF5bGlzdHPyBgQKAkIA');

  const ChannelTab(this.params);
  final String params;
}

/// Everything the app wants to know from YouTube, except the video itself.
class YouTube {
  YouTube(this.tube);
  final Tube tube;

  /// The choices of a search, packed the way YouTube wants them (a small protobuf message).
  static String searchParams({
    SearchFor what = SearchFor.videos,
    SearchOrder order = SearchOrder.best,
    SearchLength length = SearchLength.any,
    SearchAge age = SearchAge.any,
    bool live = false,
  }) {
    final inner = <int>[
      if (age != SearchAge.any) ...[0x08, age.index + 1],
      0x10,
      what.index + 1,
      if (length != SearchLength.any) ...[
        0x18,
        const [0, 1, 3, 2][length.index],
      ],
      if (live) ...[0x40, 1],
    ];
    final by = const [0, 2, 3][order.index];
    return base64Encode([
      if (by > 0) ...[0x08, by],
      0x12,
      inner.length,
      ...inner,
    ]);
  }

  Future<Page> search(
    String q, {
    SearchFor what = SearchFor.videos,
    SearchOrder order = SearchOrder.best,
    SearchLength length = SearchLength.any,
    SearchAge age = SearchAge.any,
    bool live = false,
  }) async => readPage(
    await tube.ask('search', {
      'query': q,
      'params': searchParams(what: what, order: order, length: length, age: age, live: live),
    }),
  );

  /// Looks only through the videos of one channel.
  Future<Page> searchIn(Channel c, String q) async =>
      _own(readPage(await tube.ask('browse', {'browseId': c.id, 'params': 'EgZzZWFyY2jyBgQKAloA', 'query': q})), c);

  /// The picture of a channel, and nothing else. The answer has 270 letters instead of half a million.
  Future<String?> face(String id) async {
    final j = await tube.ask(
      'browse',
      {'browseId': id},
      query: {'fields': 'metadata(channelMetadataRenderer(avatar))'},
    );
    // It comes far larger than it is ever shown.
    return picture(find(j['metadata'], 'avatar'))?.replaceFirst(RegExp(r'=s\d+-'), '=s176-');
  }

  /// Who made a video, and nothing else. Some lists leave that out.
  Future<Channel?> owner(String id) async => readOwner(
    await tube.ask(
      'next',
      {'videoId': id, 'contentCheckOk': true, 'racyCheckOk': true},
      query: {
        'fields': 'contents(twoColumnWatchNextResults(results(results(contents(videoSecondaryInfoRenderer(owner))))))',
      },
    ),
  );

  Future<Page> searchMore(String token) async => readPage(await tube.ask('search', {'continuation': token}));

  Future<List<String>> suggest(String q) async {
    final res = await tube.web.send(
      'GET',
      Uri.https('suggestqueries-clients6.youtube.com', '/complete/search', {
        'client': 'youtube',
        'ds': 'yt',
        'xhr': 't',
        'hl': 'en',
        'q': q,
      }),
      tries: 1,
    );
    if (res.statusCode != 200) return const [];
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    final a = body.indexOf('['), b = body.lastIndexOf(']');
    if (a < 0 || b < a) return const [];
    try {
      final j = jsonDecode(body.substring(a, b + 1));
      return [
        for (final s in asList(dig(j, [1]))) ?asStr(dig(s, [0])),
      ].take(8).toList();
    } on FormatException {
      return const [];
    }
  }

  Future<({Channel channel, Page page, Map<String, String> sorts})> channel(
    String id, {
    ChannelTab tab = ChannelTab.videos,
  }) async {
    final j = await tube.ask('browse', {'browseId': id, 'params': tab.params});
    final c = readChannel(j);
    if (c == null)
      throw Failure(textOf(find(j['alerts'], 'text')) ?? 'This channel is not there any more.', kind: Trouble.video);
    return (channel: c, page: _own(readPage(_tabOnly(j)), c), sorts: readSorts(j['contents']));
  }

  /// A channel without videos of a kind answers with its front page instead. That is not what was asked for.
  Object? _tabOnly(J j) {
    for (final t in findAll(j['contents'], 'tabRenderer').map(asMap)) {
      if (t?['selected'] == true && t?['content'] != null) return t!['content'];
    }
    return j['contents'];
  }

  Future<Page> more(String token, {Channel? of}) async {
    final p = readPage(await tube.ask('browse', {'continuation': token}));
    return of == null ? p : _own(p, of);
  }

  Page _own(Page p, Channel c) => Page(
    items: [
      for (final i in p.items)
        i is Video && i.channel.isEmpty ? i.copyWith(channel: c.name, channelId: c.id, avatar: c.avatar) : i,
    ],
    next: p.next,
  );

  Future<String?> channelByName(String name) async {
    final j = await tube.ask('navigation/resolve_url', {'url': 'https://www.youtube.com/$name'});
    return asStr(find(j['endpoint'], 'browseId'));
  }

  Future<({String title, Page page})> list(String id) async {
    final j = await tube.ask('browse', {'browseId': id.startsWith('VL') ? id : 'VL$id'});
    final title = asStr(find(j['metadata'], 'title')) ?? asStr(find(j['header'], 'pageTitle')) ?? 'Playlist';
    return (title: title, page: readPage(j['contents']));
  }

  Future<About> about(String id) async =>
      readAbout(await tube.ask('next', {'videoId': id, 'contentCheckOk': true, 'racyCheckOk': true}), id);

  Future<Page> moreRelated(String token) async => readPage(await tube.ask('next', {'continuation': token}));

  Future<CommentPage> comments(String token) async => readComments(await tube.ask('next', {'continuation': token}));

  /// The newest 15 of a channel in one very small answer. This is what "Following" is made of.
  Future<List<Video>> newest(String channelId) async {
    final res = await tube.web.send(
      'GET',
      Uri.https('www.youtube.com', '/feeds/videos.xml', {'channel_id': channelId}),
      tries: 2,
    );
    if (res.statusCode != 200) return const [];
    return readFeed(utf8.decode(res.bodyBytes, allowMalformed: true), channelId);
  }

  Future<Goal?> goal(String text) async {
    final g = Goal.of(text);
    if (g is! ToName) return g;
    final id = await channelByName(g.name);
    return id == null ? null : ToChannel(id);
  }
}

List<Video> readFeed(String xml, String channelId) {
  String? tag(String s, String name) => RegExp('<$name[^>]*>([^<]*)</$name>').firstMatch(s)?[1];
  String plain(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');
  final name = plain(tag(xml, 'name') ?? '');
  return [
    for (final e in RegExp(r'<entry>(.*?)</entry>', dotAll: true).allMatches(xml).map((m) => m[1]!))
      if ((tag(e, 'yt:videoId'), tag(e, 'title')) case (final id?, final title?))
        Video(
          id: id,
          title: plain(title),
          channel: name,
          channelId: channelId,
          at: DateTime.tryParse(tag(e, 'published') ?? '')?.toLocal(),
          views: int.tryParse(RegExp(r'<media:statistics views="(\d+)"').firstMatch(e)?[1] ?? ''),
          short: e.contains('youtube.com/shorts/'),
        ),
  ];
}
