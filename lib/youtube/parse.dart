import 'dart:convert';
import 'dart:math';

import '../core/json.dart';
import '../core/say.dart';
import 'models.dart';

/// Reads YouTube's answers. It looks for the parts it knows wherever they are, because YouTube moves them around often.
/// What it doesn't know (advertising, shelves of Shorts between results, polls) falls through.
const _known = {
  'videoRenderer',
  'compactVideoRenderer',
  'gridVideoRenderer',
  'playlistVideoRenderer',
  'reelItemRenderer',
  'lockupViewModel',
  'shortsLockupViewModel',
  'tileRenderer',
  'channelRenderer',
  'playlistRenderer',
};
const _never = {
  'adSlotRenderer',
  'menu',
  'inFeedAdLayoutRenderer',
  'searchPyvRenderer',
  'promotedVideoRenderer',
  'engagementPanels',
  'playerOverlays',
  'topbar',
};

Page readPage(Object? answer, {DateTime? now}) {
  final items = <Object>[];
  final seen = <String>{};
  String? next;

  void walk(Object? o) {
    if (o is List) {
      o.forEach(walk);
    } else if (o is Map) {
      for (final e in o.entries) {
        final k = e.key;
        if (_never.contains(k)) continue;
        if (_known.contains(k)) {
          final it = _item(k as String, asMap(e.value), now);
          final id = switch (it) {
            final Video v => v.id,
            final Channel c => c.id,
            final ListInfo l => l.id,
            _ => null,
          };
          if (it != null && seen.add(id!)) items.add(it);
        } else if (k == 'continuationItemRenderer') {
          // The one of the list itself comes last. Those of chips and side panels don't sit beside items.
          next = _token(e.value) ?? next;
        } else {
          walk(e.value);
        }
      }
    }
  }

  final m = asMap(answer);
  walk(
    m == null
        ? answer
        : {
            for (final e in m.entries)
              if (e.key != 'header' && e.key != 'metadata' && e.key != 'microformat') e.key: e.value,
          },
  );
  return Page(items: items, next: next);
}

String? _token(Object? o) {
  final c = find(o, 'continuationCommand');
  return asStr(asMap(c)?['token']);
}

Object? _item(String kind, J? m, DateTime? now) => m == null
    ? null
    : switch (kind) {
        'channelRenderer' => _channel(m),
        'playlistRenderer' => _playlist(m),
        'lockupViewModel' => _lockup(m, now),
        'shortsLockupViewModel' => _shortLockup(m),
        'tileRenderer' => readTile(m, now: now),
        _ => _renderer(kind, m, now),
      };

String? picture(Object? thumbs) {
  final l = asList(asMap(thumbs)?['thumbnails'] ?? asMap(thumbs)?['sources']);
  final u = l.isEmpty ? null : asStr(asMap(l.last)?['url']);
  return u != null && u.startsWith('//') ? 'https:$u' : u;
}

String? _channelId(Object? o) => asStr(find(o, 'browseId', (v) => v is String && v.startsWith('UC')));

Video? _renderer(String kind, J m, DateTime? now) {
  final id = asStr(m['videoId']);
  final title = textOf(m['title']) ?? textOf(m['headline']);
  if (id == null || title == null) return null;
  final by = m['ownerText'] ?? m['longBylineText'] ?? m['shortBylineText'];
  final info = textOf(m['videoInfo']);
  final when = textOf(m['publishedTimeText']) ?? info?.split('•').last.trim();
  final views = textOf(m['viewCountText']) ?? textOf(m['shortViewCountText']) ?? info?.split('•').first;
  final styles = [
    for (final o in asList(m['thumbnailOverlays'])) asStr(dig(o, ['thumbnailOverlayTimeStatusRenderer', 'style'])),
    for (final b in asList(m['badges'])) asStr(dig(b, ['metadataBadgeRenderer', 'style'])),
  ];
  final labels = [
    for (final b in asList(m['badges'])) asStr(dig(b, ['metadataBadgeRenderer', 'label'])) ?? '',
  ];
  final start = asInt(dig(m, ['upcomingEventData', 'startTime']));
  final isShort =
      kind == 'reelItemRenderer' ||
      styles.contains('SHORTS') ||
      find(m['navigationEndpoint'], 'reelWatchEndpoint') != null;
  return Video(
    id: id,
    title: title,
    channel: textOf(by) ?? '',
    channelId: _channelId(by),
    avatar: picture(dig(m, ['channelThumbnailSupportedRenderers', 'channelThumbnailWithLinkRenderer', 'thumbnail'])),
    seconds: asInt(m['lengthSeconds']) ?? readClock(textOf(m['lengthText'])),
    views: readCount(views),
    at: readAgo(when, now: now),
    atText: start == null ? null : _starts(DateTime.fromMillisecondsSinceEpoch(start * 1000)),
    live: styles.contains('LIVE') || styles.contains('BADGE_STYLE_TYPE_LIVE_NOW'),
    soon: start != null,
    short: isShort,
    members: styles.contains('BADGE_STYLE_TYPE_MEMBERS_ONLY') || labels.any(_membersOnly),
  );
}

bool _membersOnly(String s) => RegExp(r'^members (only|first)', caseSensitive: false).hasMatch(s.trim());

String _starts(DateTime t) => 'Starts ${t.day}.${t.month}. at ${t.hour}:${t.minute.toString().padLeft(2, '0')}';

Object? _lockup(J m, DateTime? now) {
  final id = asStr(m['contentId']);
  final type = asStr(m['contentType']) ?? '';
  final meta = dig(m, ['metadata', 'lockupMetadataViewModel']);
  final title = textOf(dig(meta, ['title']));
  if (id == null || title == null) return null;
  final parts = <(String, String)>[
    for (final r in asList(dig(meta, ['metadata', 'contentMetadataViewModel', 'metadataRows'])))
      for (final p in asList(asMap(r)?['metadataParts']))
        (textOf(asMap(p)?['text']) ?? '', asStr(asMap(p)?['accessibilityLabel']) ?? textOf(asMap(p)?['text']) ?? ''),
  ];
  final badges = [
    for (final b in findAll(m['contentImage'], 'thumbnailBadgeViewModel'))
      (asStr(asMap(b)?['text']) ?? '', asStr(asMap(b)?['badgeStyle']) ?? ''),
    for (final b in findAll(meta, 'badgeViewModel'))
      (asStr(asMap(b)?['badgeText']) ?? '', asStr(asMap(b)?['badgeStyle']) ?? ''),
  ];
  if (RegExp('PLAYLIST|PODCAST|ALBUM|COURSE|SHOW').hasMatch(type)) {
    return ListInfo(
      id: id,
      title: title,
      channel: parts.isEmpty || parts.first.$1 == 'Playlist' ? '' : parts.first.$1,
      count: badges
          .map(
            (b) => RegExp(r'^[\d,.]+[km]?\s+(video|episode|lesson)', caseSensitive: false).hasMatch(b.$1)
                ? readCount(b.$1)
                : null,
          )
          .nonNulls
          .firstOrNull,
      picture: RegExp(r'/vi(?:_webp)?/([\w-]{11})/').firstMatch(picture(find(m['contentImage'], 'image')) ?? '')?[1],
    );
  }
  if (type.contains('CHANNEL')) {
    return Channel(
      id: id,
      name: title,
      avatar: picture(find(m['contentImage'], 'image')),
      followers: parts.map((p) => p.$1.contains('subscriber') ? readCount(p.$1) : null).nonNulls.firstOrNull,
    );
  }
  if (!type.contains('VIDEO') && !type.contains('SHORT')) return null;
  int? views;
  DateTime? at;
  String? atText;
  var watching = false;
  String? channel;
  for (final (text, label) in parts) {
    final l = label.toLowerCase();
    if (l.contains('watching')) {
      watching = true;
      views = readCount(text);
    } else if (l.endsWith('views') || l.endsWith('view')) {
      views = readCount(text);
    } else if (readAgo(label, now: now) case final d?) {
      at = d;
    } else if (RegExp(r'^(premieres|scheduled|starts)', caseSensitive: false).hasMatch(text)) {
      atText = text;
    } else if (l.contains('waiting')) {
      atText ??= 'Starts soon';
    } else {
      channel ??= text.isEmpty ? null : text;
    }
  }
  final time = badges.map((b) => readClock(b.$1)).nonNulls.firstOrNull;
  return Video(
    id: id,
    title: title,
    channel: channel ?? '',
    channelId: _channelId(asMap(meta)?['image']) ?? _channelId(asMap(meta)?['metadata']),
    avatar:
        picture(dig(asMap(meta)?['image'], ['decoratedAvatarViewModel', 'avatar', 'avatarViewModel', 'image'])) ??
        picture(find(asMap(meta)?['image'], 'image')),
    seconds: time,
    views: views,
    at: at,
    atText: atText,
    live: watching || badges.any((b) => b.$2.contains('LIVE') || b.$1.toUpperCase() == 'LIVE'),
    soon: atText != null || badges.any((b) => b.$1.toUpperCase() == 'UPCOMING'),
    short: type.contains('SHORT') || badges.any((b) => b.$1.toUpperCase() == 'SHORTS'),
    members: badges.any((b) => b.$2.contains('MEMBER') || _membersOnly(b.$1)),
  );
}

Video? _shortLockup(J m) {
  final id =
      RegExp(r'([\w-]{11})$').firstMatch(asStr(m['entityId']) ?? '')?[1] ??
      asStr(asMap(find(m['onTap'], 'reelWatchEndpoint'))?['videoId']);
  final title = textOf(dig(m, ['overlayMetadata', 'primaryText']));
  if (id == null || title == null) return null;
  // The number of views moves around: under the title in rows, before that alone, and always in what is read aloud.
  final aloud = RegExp(
    r'([\d.,]+(?:\s*(?:thousand|million|billion))?|no) views?\b',
    caseSensitive: false,
  ).allMatches(asStr(m['accessibilityText']) ?? '').lastOrNull?[0];
  final views = [
    for (final p in findAll(m['overlayMetadata'], 'metadataParts').expand(asList)) textOf(asMap(p)?['text']),
    textOf(dig(m, ['overlayMetadata', 'secondaryText'])),
    aloud,
  ].nonNulls.where((t) => t.contains('view')).map(readCount).nonNulls.firstOrNull;
  final tall = asStr(asMap(asList(asMap(find(m['thumbnailViewModel'], 'image'))?['sources']).firstOrNull)?['url']);
  return Video(id: id, title: title, views: views, short: true, tall: tall);
}

/// Who made a video, out of the answer to a question for nothing else.
Channel? readOwner(Object? answer) {
  final o = asMap(find(answer, 'videoOwnerRenderer'));
  final id = _channelId(o?['navigationEndpoint']) ?? _channelId(o), name = textOf(o?['title']);
  if (id == null) return null;
  return Channel(
    id: id,
    name: name ?? '',
    avatar: picture(o?['thumbnail']) ?? picture(find(find(o, 'avatar'), 'image')),
    followers: readCount(textOf(o?['subscriberCountText'])),
  );
}

Channel? _channel(J m) {
  final id = asStr(m['channelId']), name = textOf(m['title']);
  if (id == null || name == null) return null;
  // YouTube mixes the two up: the handle is where the followers should be, and the followers where the number of videos should.
  final texts = [textOf(m['subscriberCountText']) ?? '', textOf(m['videoCountText']) ?? ''];
  return Channel(
    id: id,
    name: name,
    avatar: picture(m['thumbnail']),
    handle: texts.where((t) => t.startsWith('@')).firstOrNull,
    followers: texts.where((t) => t.contains('subscriber')).map(readCount).firstOrNull,
    about: textOf(m['descriptionSnippet']) ?? '',
  );
}

ListInfo? _playlist(J m) {
  final id = asStr(m['playlistId']), title = textOf(m['title']);
  if (id == null || title == null) return null;
  return ListInfo(
    id: id,
    title: title,
    channel: textOf(m['shortBylineText']) ?? '',
    count: asInt(m['videoCount']),
    picture: asStr(find(m, 'videoId')),
  );
}

/// Pictures of channels have an address of their own, wherever they stand.
String? _face(Object? o) => findAll(
  o,
  'url',
).whereType<String>().where((u) => RegExp(r'//yt\d\.(ggpht|googleusercontent)\.com/').hasMatch(u)).firstOrNull;

/// The television's kind of card. It is what the signed-in feed is made of.
Object? readTile(J m, {DateTime? now}) {
  final type = asStr(m['contentType']) ?? '';
  final id = asStr(m['contentId']);
  final meta = dig(m, ['metadata', 'tileMetadataRenderer']);
  final title = textOf(asMap(meta)?['title']) ?? textOf(asMap(find(m['header'], 'tileMetadataRenderer'))?['title']);
  if (id == null || title == null) return null;
  final lines = [
    for (final l in asList(asMap(meta)?['lines']))
      [
        for (final i in asList(dig(l, ['lineRenderer', 'items']))) ?textOf(dig(i, ['lineItemRenderer', 'text'])),
      ].where((t) => t.trim().isNotEmpty && t.trim() != '•').toList(),
  ];
  final flat = lines.expand((l) => l).toList();
  final header = dig(m, ['header', 'tileHeaderRenderer']);
  if (type.endsWith('CHANNEL')) {
    return Channel(
      id: id,
      name: title,
      avatar: picture(asMap(header)?['thumbnail']),
      followers: flat.where((t) => t.contains('subscriber')).map(readCount).firstOrNull,
    );
  }
  if (type.endsWith('PLAYLIST')) return ListInfo(id: id, title: title, channel: flat.firstOrNull ?? '');
  if (!type.endsWith('VIDEO') && !type.endsWith('SHORTS')) return null;
  final overlay = [
    for (final o in asList(asMap(header)?['thumbnailOverlays'])) asMap(asMap(o)?['thumbnailOverlayTimeStatusRenderer']),
  ].nonNulls.firstOrNull;
  final style = asStr(overlay?['style']) ?? '';
  final badges = findAll(
    asMap(meta)?['lines'],
    'metadataBadgeRenderer',
  ).map((b) => asStr(asMap(b)?['label']) ?? '').toList();
  final live = style == 'LIVE' || flat.any((t) => t.contains('watching'));
  final who = lines.isEmpty ? null : lines.first.where((t) => !badges.contains(t)).firstOrNull;
  return Video(
    id: id,
    title: title,
    channel: who ?? '',
    channelId: _channelId(m['onLongPressCommand']) ?? _channelId(m['menu']),
    avatar: picture(find(m['onLongPressCommand'], 'avatar')) ?? _face(m['onLongPressCommand']),
    seconds: readClock(textOf(overlay?['text'])),
    views: flat.where((t) => RegExp(r'(views?|watching)$').hasMatch(t.trim())).map(readCount).firstOrNull,
    at: flat.map((t) => readAgo(t, now: now)).nonNulls.firstOrNull,
    live: live,
    soon: style == 'UPCOMING',
    short: type.endsWith('SHORTS') || style == 'SHORTS',
    members: badges.any(_membersOnly),
  );
}

/// The signed-in home, or the signed-in list of new videos.
Page readTv(Object? answer, {DateTime? now}) {
  final shelves = <({String title, List<Video> videos})>[];
  final flat = <Object>[];
  final seen = <String>{};
  for (final s in findAll(answer, 'sectionListRenderer') + findAll(answer, 'sectionListContinuation')) {
    for (final part in asList(asMap(s)?['contents'])) {
      final shelf = asMap(asMap(part)?['shelfRenderer']);
      final title = textOf(find(shelf?['headerRenderer'], 'title')) ?? textOf(shelf?['title']) ?? '';
      final tiles = readPage(part, now: now).items
          .where(
            (i) => seen.add(
              i is Video
                  ? i.id
                  : i is Channel
                  ? i.id
                  : (i as ListInfo).id,
            ),
          )
          .toList();
      flat.addAll(tiles);
      final v = tiles.whereType<Video>().toList();
      if (v.isNotEmpty) shelves.add((title: title, videos: v));
    }
  }
  if (flat.isEmpty) flat.addAll(readPage(answer, now: now).items);
  return Page(items: flat, shelves: shelves, next: _tvNext(answer));
}

List<Channel> readFollowed(Object? answer) {
  final out = <String, Channel>{};
  for (final t in findAll(answer, 'tabRenderer').map(asMap)) {
    final name = textOf(t?['title']), params = asStr(dig(t, ['endpoint', 'browseEndpoint', 'params']));
    if (name == null || params == null) continue;
    try {
      final raw = latin1.decode(base64Decode(base64.normalize(Uri.decodeComponent(params))));
      final id = RegExp(r'UC[\w-]{22}').firstMatch(raw)?[0];
      if (id != null) out[id] = Channel(id: id, name: name, avatar: picture(t?['thumbnail']));
    } on FormatException {
      continue;
    }
  }
  return out.values.toList();
}

/// The last one belongs to the page. Those before it belong to single rows.
String? _tvNext(Object? answer) {
  for (final key in [
    'sectionListRenderer',
    'sectionListContinuation',
    'gridContinuation',
    'gridRenderer',
    'playlistVideoListRenderer',
    'playlistVideoListContinuation',
  ]) {
    for (final s in findAll(answer, key)) {
      final t = asStr(dig(s, ['continuations', 0, 'nextContinuationData', 'continuation']));
      if (t != null) return t;
    }
  }
  return null;
}

Channel? readChannel(J answer) {
  final meta = asMap(find(answer['metadata'], 'channelMetadataRenderer'));
  final header = asMap(answer['header']);
  final id = asStr(meta?['externalId']);
  final name = asStr(meta?['title']) ?? asStr(asMap(header?['pageHeaderRenderer'])?['pageTitle']);
  if (id == null || name == null) return null;
  final parts = [for (final p in findAll(header, 'metadataParts').expand(asList)) textOf(asMap(p)?['text']) ?? ''];
  return Channel(
    id: id,
    name: name,
    avatar: picture(meta?['avatar']),
    handle: parts.where((t) => t.startsWith('@')).firstOrNull,
    followers: parts.where((t) => t.contains('subscriber')).map(readCount).firstOrNull,
    videos: parts.where((t) => RegExp(r'videos?$').hasMatch(t)).map(readCount).firstOrNull,
    about: asStr(meta?['description']) ?? '',
    banner: picture(find(find(header, 'imageBannerViewModel'), 'image')),
  );
}

/// The buttons "Latest", "Popular" and "Oldest" on a channel.
Map<String, String> readSorts(Object? answer) {
  final out = <String, String>{};
  for (final c in [...findAll(answer, 'chipViewModel'), ...findAll(answer, 'chipCloudChipRenderer')]) {
    final name = textOf(asMap(c)?['text']), t = _token(c);
    if (name != null && t != null) out[name] = t;
  }
  return out;
}

About readAbout(J answer, String id, {DateTime? now}) {
  final main = dig(answer, ['contents', 'twoColumnWatchNextResults', 'results', 'results', 'contents']);
  final first = asMap(find(main, 'videoPrimaryInfoRenderer'));
  final second = asMap(find(main, 'videoSecondaryInfoRenderer'));
  final owner = asMap(find(second, 'videoOwnerRenderer'));
  final views = asMap(find(first?['viewCount'], 'videoViewCountRenderer'));
  final like = asStr(find(find(first, 'likeButtonViewModel'), 'accessibilityText')) ?? '';
  final date = textOf(first?['dateText']) ?? '';
  final text = textOf(second?['attributedDescription']) ?? textOf(second?['description']) ?? '';
  final side = readPage(dig(answer, ['contents', 'twoColumnWatchNextResults', 'secondaryResults']), now: now);
  final chapters = <Chapter>[];
  for (final p in asList(answer['engagementPanels'])) {
    final s = asMap(asMap(p)?['engagementPanelSectionListRenderer']);
    final name = '${s?['targetId'] ?? s?['panelIdentifier']}';
    if (!name.contains('macro-markers') || chapters.isNotEmpty && name.contains('auto')) continue;
    final found = [
      for (final c in findAll(s, 'macroMarkersListItemRenderer').map(asMap))
        if ((readClock(textOf(c?['timeDescription'])), textOf(c?['title'])) case (final t?, final String title))
          Chapter(t.toDouble(), title),
    ];
    if (found.length > 1) {
      chapters
        ..clear()
        ..addAll(found);
    }
  }
  if (chapters.isEmpty) chapters.addAll(chaptersIn(text));
  final heat = <double>[];
  for (final l in findAll(
    answer['frameworkUpdates'],
    'macroMarkersListEntity',
  ).map((e) => asMap(asMap(e)?['markersList']))) {
    if (l?['markerType'] != 'MARKER_TYPE_HEATMAP') continue;
    for (final h in asList(l?['markers'])) {
      if (asMap(h)?['intensityScoreNormalized'] case final num n) heat.add(n.toDouble());
    }
  }
  String? comments, commentCount;
  for (final s in asList(main).map((s) => asMap(asMap(s)?['itemSectionRenderer']))) {
    final n = '${s?['sectionIdentifier']} ${s?['targetId']}';
    if (n.contains('comment-item') || n.contains('comments-section')) comments = _token(s) ?? comments;
  }
  for (final p in asList(answer['engagementPanels'])) {
    final s = asMap(asMap(p)?['engagementPanelSectionListRenderer']);
    if ('${s?['targetId'] ?? s?['panelIdentifier']}'.contains('comments-section')) {
      comments ??= _token(s?['content']);
      commentCount = textOf(dig(s, ['header', 'engagementPanelTitleHeaderRenderer', 'contextualInfo']));
    }
  }
  final said = findAll(answer['engagementPanels'], 'howThisWasMadeSectionViewModel');
  return About(
    video: Video(
      id: id,
      title: textOf(first?['title']) ?? '',
      channel: textOf(owner?['title']) ?? '',
      channelId: _channelId(owner?['navigationEndpoint']) ?? _channelId(owner),
      avatar: picture(owner?['thumbnail']) ?? picture(find(find(owner, 'avatar'), 'image')),
      views: readCount(textOf(views?['viewCount'])),
      at: readDate(date) ?? readAgo(textOf(first?['relativeDateText']), now: now),
      live: views?['isLive'] == true,
    ),
    text: text,
    likes: readCount(
      RegExp(r'[\d,.]+[kmb]?').firstMatch(like)?[0] ?? textOf(asMap(find(first, 'likeButtonViewModel'))?['title']),
    ),
    chapters: chapters,
    heat: heat,
    related: side.videos,
    relatedNext: side.next,
    commentsToken: comments,
    commentCount: commentCount,
    followers: readCount(textOf(owner?['subscriberCountText'])),
    ai:
        said.isNotEmpty && '$said'.toLowerCase().contains('altered or synthetic') ||
        '$said'.toLowerCase().contains('made with ai'),
  );
}

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

/// `Jul 24, 2020`, `24 Jul 2020`, `Premiered Jul 24, 2020`.
DateTime? readDate(String s) {
  final y = RegExp(r'\b(20\d\d|19\d\d)\b').firstMatch(s)?[1];
  final mon = RegExp(r'[A-Za-z]{3,}')
      .allMatches(s)
      .map((m) => _months.indexOf(m[0]!.substring(0, 3).toLowerCase()))
      .where((i) => i >= 0)
      .lastOrNull;
  final d = RegExp(r'\b(\d{1,2})\b').firstMatch(s)?[1];
  return y == null || mon == null || d == null ? null : DateTime(int.parse(y), mon + 1, int.parse(d));
}

/// Chapters that somebody wrote into the description, one per line: `2:44 What it is`.
List<Chapter> chaptersIn(String text) {
  final out = <Chapter>[];
  for (final l in text.split('\n')) {
    final m =
        RegExp(r'^\W*((?:\d+:)?\d{1,2}:\d{2})\b[\s\-–—:|)\]]*(.*)$').firstMatch(l) ??
        RegExp(r'^(.{2,}?)[\s\-–—:|(\[]+((?:\d+:)?\d{1,2}:\d{2})\W*$').firstMatch(l);
    if (m == null) continue;
    final a = readClock(m[1]), t = a ?? readClock(m[2]), title = (a == null ? m[1] : m[2])!.trim();
    if (t == null || title.isEmpty || (out.isNotEmpty && t <= out.last.start)) continue;
    out.add(Chapter(t.toDouble(), title));
  }
  return out.length > 1 && out.first.start < 1 ? out : const [];
}

CommentPage readComments(J answer) {
  final byKey = <String, J>{};
  for (final p in findAll(answer['frameworkUpdates'], 'payload')) {
    final c = asMap(asMap(p)?['commentEntityPayload']);
    if (c != null) byKey['${c['key']}'] = c;
  }
  final hearts = {
    for (final p in findAll(answer['frameworkUpdates'], 'engagementToolbarStateEntityPayload').map(asMap))
      if (p?['heartState'] == 'TOOLBAR_HEART_STATE_HEARTED') p?['key'],
  };
  Comment? read(J? view, {Object? replies}) {
    final c = byKey['${view?['commentKey']}'];
    final p = asMap(c?['properties']), a = asMap(c?['author']), t = asMap(c?['toolbar']);
    final text = textOf(p?['content']);
    if (c == null || text == null) return null;
    final likes = asStr(t?['likeCountNotliked'])?.trim();
    return Comment(
      id: asStr(p?['commentId']) ?? '${view?['commentKey']}',
      text: text,
      by: (asStr(a?['displayName']) ?? '').replaceFirst('@', ''),
      avatar: asStr(a?['avatarThumbnailUrl']),
      likes: likes == null || likes.isEmpty || likes == '0' ? null : likes,
      when: asStr(p?['publishedTime']) ?? '',
      pinned: view?['pinnedText'] != null,
      hearted: hearts.contains(p?['toolbarStateKey']),
      maker: a?['isCreator'] == true,
      replies: readCount(asStr(t?['replyCount'])) ?? 0,
      repliesToken: _token(replies),
      channelId: asStr(a?['channelId']),
    );
  }

  final out = <Comment>[];
  String? next;
  for (final part in asList(answer['onResponseReceivedEndpoints'])) {
    final m = asMap(asMap(part)?['reloadContinuationItemsCommand'] ?? asMap(part)?['appendContinuationItemsAction']);
    for (final i in asList(m?['continuationItems']).map(asMap)) {
      final thread = asMap(i?['commentThreadRenderer']);
      final view = thread == null
          ? asMap(i?['commentViewModel'])
          : asMap(dig(thread, ['commentViewModel', 'commentViewModel']));
      if (view != null) {
        final c = read(view, replies: thread?['replies']);
        if (c != null) out.add(c);
      }
      if (i?['continuationItemRenderer'] case final Object c) next = _token(c);
    }
  }
  final header = asMap(find(answer, 'commentsHeaderRenderer'));
  final sorts = asList(find(header, 'subMenuItems'));
  return CommentPage(
    out,
    next,
    newestToken: sorts.length > 1 ? _token(sorts[1]) : null,
    count: textOf(header?['countText']),
  );
}

/// A finished answer of `player` as something to play. Null when there is nothing playable in it.
Stream? readPlayer(J answer, String client, {String agent = '', DateTime? now}) {
  final d = asMap(answer['videoDetails']), s = asMap(answer['streamingData']);
  final id = asStr(d?['videoId']);
  if (id == null || s == null) return null;
  final formats = <Format>[];
  for (final f in asList(s['adaptiveFormats']).map(asMap).nonNulls) {
    final url = asStr(f['url']), mime = asStr(f['mimeType']) ?? '';
    if (url == null) continue;
    final track = asMap(f['audioTrack']);
    final trackId = asStr(track?['id']) ?? '';
    final color = asStr(dig(f, ['colorInfo', 'transferCharacteristics'])) ?? '';
    (int, int)? range(String k) {
      final a = asInt(dig(f, [k, 'start'])), b = asInt(dig(f, [k, 'end']));
      return a == null || b == null ? null : (a, b);
    }

    formats.add(
      Format(
        itag: asInt(f['itag']) ?? 0,
        url: url,
        mime: mime.split(';').first,
        codec: RegExp(r'codecs="([^"]+)"').firstMatch(mime)?[1] ?? '',
        width: asInt(f['width']) ?? 0,
        height: asInt(f['height']) ?? 0,
        fps: asInt(f['fps']) ?? 0,
        bitrate: asInt(f['bitrate']) ?? 0,
        bytes: asInt(f['contentLength']),
        init: range('initRange'),
        index: range('indexRange'),
        lang: trackId.isEmpty ? null : trackId.split('.').first,
        trackName: asStr(track?['displayName']),
        // `.4` is the voice it was made with, `.3` a dubbed one. Not every video says so, then the default is the original.
        original:
            track == null || trackId.endsWith('.4') || (!trackId.contains('.') && track['audioIsDefault'] == true),
        drc: f['isDrc'] == true,
        hdr: color.contains('2084') || color.contains('B67') || color.contains('ARIB'),
      ),
    );
  }
  if (formats.isNotEmpty && !formats.any((f) => !f.isVideo && f.original)) {
    // Better a voice that may be dubbed than none.
    for (var i = 0; i < formats.length; i++) {
      final f = formats[i];
      if (!f.isVideo)
        formats[i] = Format(
          itag: f.itag,
          url: f.url,
          mime: f.mime,
          codec: f.codec,
          bitrate: f.bitrate,
          bytes: f.bytes,
          init: f.init,
          index: f.index,
          lang: f.lang,
          trackName: f.trackName,
          drc: f.drc,
        );
    }
  }
  final hls = asStr(s['hlsManifestUrl']);
  if (hls == null && formats.isEmpty) return null;
  final captions = [
    for (final c in asList(
      dig(answer, ['captions', 'playerCaptionsTracklistRenderer', 'captionTracks']),
    ).map(asMap).nonNulls)
      if (asStr(c['baseUrl']) case final u?)
        Caption(
          url: u,
          name: textOf(c['name']) ?? asStr(c['languageCode']) ?? '',
          lang: asStr(c['languageCode']) ?? '',
          auto: c['kind'] == 'asr',
        ),
  ];
  final secs = asInt(d?['lengthSeconds']) ?? 0;
  final live = d?['isLive'] == true;
  final loud = dig(answer, ['playerConfig', 'audioConfig', 'loudnessDb']);
  return Stream(
    video: Video(
      id: id,
      title: asStr(d?['title']) ?? '',
      channel: asStr(d?['author']) ?? '',
      channelId: asStr(d?['channelId']),
      seconds: live || secs == 0 ? null : secs,
      views: asInt(d?['viewCount']),
      live: live,
    ),
    by: client,
    hls: hls,
    formats: formats,
    captions: captions,
    storyboard: readStoryboard(asStr(find(answer['storyboards'], 'spec')), secs),
    loudness: loud is num ? loud.toDouble() : null,
    agent: agent,
    live: live,
    text: asStr(d?['shortDescription']) ?? '',
    until: (now ?? DateTime.now()).add(Duration(seconds: max(60, (asInt(s['expiresInSeconds']) ?? 21540) - 300))),
  );
}

/// `https://…/storyboard3_L$L/$N.jpg?sqp=…|48#27#100#10#10#0#default#rs$…|80#45#103#10#10#10000#M$M#rs$…`
Storyboard? readStoryboard(String? spec, int seconds) {
  if (spec == null) return null;
  final parts = spec.split('|');
  for (var l = parts.length - 1; l > 0; l--) {
    final p = parts[l].split('#');
    if (p.length < 8) continue;
    final n = p.map(int.tryParse).toList();
    final w = n[0], h = n[1], count = n[2], cols = n[3], rows = n[4], ms = n[5];
    if (w == null ||
        h == null ||
        count == null ||
        cols == null ||
        rows == null ||
        w > 200 ||
        count < 1 ||
        cols < 1 ||
        rows < 1)
      continue;
    final every = ms != null && ms > 0 ? ms / 1000 : seconds / count;
    if (every <= 0) continue;
    return Storyboard(
      url: '${parts[0].replaceFirst(r'$L', '${l - 1}').replaceFirst(r'$N', p[6])}&sigh=${p[7]}',
      width: w,
      height: h,
      count: count,
      cols: cols,
      rows: rows,
      every: every,
    );
  }
  return null;
}
