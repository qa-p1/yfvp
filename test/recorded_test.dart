// Reads whole answers that YouTube really gave, when a folder with them is there. They are not kept in this repository:
//   git clone https://github.com/TeamNewPipe/NewPipeExtractor   (YFVP_RECORDED=its folder)
//   git clone https://github.com/yuliskov/MediaServiceCore      (YFVP_TV=its folder)
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfvp/core/json.dart';
import 'package:yfvp/youtube/models.dart';
import 'package:yfvp/youtube/parse.dart';

void main() {
  final a = Platform.environment['YFVP_RECORDED'], tv = Platform.environment['YFVP_TV'];
  J web(String p) {
    final f = File('$a/extractor/src/test/resources/mocks/v1/org/schabi/newpipe/extractor/services/youtube/$p.json');
    return jsonDecode(asMap(asMap(jsonDecode(f.readAsStringSync()))!['response'])!['responseBody']! as String) as J;
  }

  void good(List<Video> v, int least, {bool who = true, bool time = true, bool when = true}) {
    expect(v.length, greaterThanOrEqualTo(least));
    for (final x in v) {
      expect(x.id.length, 11, reason: x.title);
      expect(x.title, isNotEmpty);
      if (who) expect(x.channel, isNotEmpty, reason: '${x.toJson()}');
      if (who) expect(x.channelId, startsWith('UC'), reason: '${x.toJson()}');
      if (time && !x.live && !x.soon && !x.short) expect(x.seconds, greaterThan(0), reason: '${x.toJson()}');
      if (when && !x.live && !x.soon) expect(x.at, isNotNull, reason: '${x.toJson()}');
    }
  }

  group('recorded', skip: a == null ? 'YFVP_RECORDED is not set' : null, () {
    test('search', () {
      final p = readPage(web('search/youtubesearchextractor/videos/generated_mock_1'));
      good(p.videos, 20);
      expect(p.next, isNotNull);
      expect(p.videos.where((v) => v.views != null).length, greaterThan(18));
      final more = readPage(web('search/youtubesearchextractor/videos/generated_mock_2'));
      good(more.videos, 15);
      expect(more.next, isNot(p.next));
    });
    test('search for channels and lists', () {
      final c = readPage(web('search/youtubesearchextractor/channel/generated_mock_1')).items
          .whereType<Channel>()
          .toList();
      expect(c.length, 20);
      expect(c.first.followers, 348000);
      expect(c.first.handle, '@tutorialismic');
      final l = readPage(web('search/youtubesearchextractor/playlists/generated_mock_1')).items
          .whereType<ListInfo>()
          .toList();
      expect(l.length, 20);
      expect(l.where((x) => x.count != null && x.picture != null).length, greaterThan(15));
    });
    test('channel', () {
      final j = web('youtubechannelextractor/kurzgesagt/generated_mock_1');
      final c = readChannel(j)!;
      expect(c.name, 'Kurzgesagt – In a Nutshell');
      expect(c.followers, 25700000);
      expect(c.videos, 394);
      expect(c.handle, '@kurzgesagt');
      expect(c.avatar, startsWith('https://'));
      expect(c.banner, startsWith('https://'));
      final p = readPage(j['contents']);
      good(p.videos, 30, who: false);
      expect(p.next, isNotNull);
      expect(readSorts(j['contents']).keys, containsAll(['Latest', 'Popular', 'Oldest']));
      good(readPage(web('youtubechanneltabextractor/videos/generated_mock_3')).videos, 30, who: false);
      final s = readPage(web('youtubechanneltabextractor/shorts/generated_mock_1')).videos;
      expect(s.length, 48);
      expect(s.every((v) => v.short && v.views != null), isTrue);
      expect(
        readPage(web('youtubechanneltabextractor/playlists/generated_mock_2')).items.whereType<ListInfo>().length,
        30,
      );
    });
    test('around a video', () {
      final x = readAbout(
        web('stream/youtubestreamextractordefault/streamsegmentsmailab/generated_mock_5'),
        'ud9d5cMDP_0',
      );
      expect(x.video.title, 'Vitamin D wissenschaftlich geprüft');
      expect(x.video.views, 2144873);
      expect(x.video.channel, 'MAITHINK X');
      expect(x.video.channelId, startsWith('UC'));
      expect(x.video.avatar, startsWith('https://'));
      expect(x.video.at?.year, 2020);
      expect(x.likes, 73113);
      expect(x.followers, greaterThan(1000000));
      expect(x.chapters.length, 7);
      expect(x.chapters[1].title, 'Was ist Vitamin D?');
      expect(x.chapters[1].start, 164);
      expect(x.heat.length, 100);
      expect(x.text, contains('Vitamin'));
      expect(x.commentsToken, isNotNull);
      expect(x.commentCount, isNotNull);
      expect(x.ai, isFalse);
      good(x.related, 18);
    });
    test('comments', () {
      final p = readComments(web('youtubecommentsextractor/pinned/generated_mock_2'));
      expect(p.comments.length, 20);
      expect(p.comments.first.pinned, isTrue);
      expect(p.comments.first.maker, isTrue);
      expect(p.comments.first.replies, 76);
      expect(p.comments.first.repliesToken, isNotNull);
      expect(p.next, isNotNull);
      expect(p.newestToken, isNotNull);
      final r = readComments(web('youtubecommentsextractor/replies/generated_mock_3'));
      expect(r.comments.length, 10);
      expect(r.next, isNotNull);
    });
    test('the video itself', () {
      final s = readPlayer(
        web('stream/youtubestreamextractordefault/audiotracklanguage/generated_mock_1'),
        'VISIONOS',
      )!;
      expect(s.hls, startsWith('https://manifest.googlevideo.com/'));
      expect(s.heights, [1080, 720, 480, 360, 240, 144]);
      final sound = s.formats.where((f) => !f.isVideo && f.original).toList();
      expect(sound, isNotEmpty);
      expect(sound.every((f) => f.lang == 'en'), isTrue);
      expect(s.captions.length, greaterThan(3));
      expect(s.storyboard, isNotNull);
      final t = readPlayer(
        web('stream/youtubestreamextractordefault/streamsegmentsmailab/generated_mock_1'),
        'VISIONOS',
      )!;
      expect(t.storyboard!.at(125).url, contains('storyboard3_L2/M0.jpg'));
      expect(readPlayer(web('stream/youtubestreamextractorlivestream/generated_mock_1'), 'VISIONOS')!.live, isTrue);
    });
  });

  group('television', skip: tv == null ? 'YFVP_TV is not set' : null, () {
    J read(String f) => jsonDecode(File('$tv/youtubeapi/src/test/resources/browse/tv/$f').readAsStringSync()) as J;
    test('home', () {
      for (final f in ['2025.07.30_home.json', '2025.07.30_home_continuation.json']) {
        final p = readTv(read(f));
        expect(p.videos.length, greaterThan(4), reason: f);
        expect(p.next, isNotNull);
        expect(p.shelves, isNotEmpty);
        good(p.videos, 5, who: false, when: false);
        stdout.writeln(
          '$f ${p.videos.length} shelves ${p.shelves.map((s) => '${s.title}:${s.videos.length}')} with channel ${p.videos.where((v) => v.channelId != null).length} named ${p.videos.where((v) => v.channel.isNotEmpty).length} dated ${p.videos.where((v) => v.at != null).length}',
        );
      }
    });
    test('new videos', () {
      for (final f in ['2026.02.21_subscriptions.json', '2025.08.22_subscriptions_continuation.json']) {
        final p = readTv(read(f));
        expect(p.videos.length, greaterThan(10), reason: f);
        expect(p.next, isNotNull);
        good(p.videos, 10, who: false, when: false);
        stdout.writeln(
          '$f ${p.videos.length} ${p.items.whereType<Channel>().length} channels, live ${p.videos.where((v) => v.live).length} named ${p.videos.where((v) => v.channel.isNotEmpty).length} dated ${p.videos.where((v) => v.at != null).length}',
        );
      }
      final all = readFollowed(read('2026.02.21_subscriptions.json'));
      expect(all.length, 956);
      expect(all.first.name, 'FastGoerTV');
      expect(all.every((c) => c.id.length == 24 && c.avatar != null), isTrue);
      for (final f in ['all_channels.json', 'guide.json', 'history.json']) {
        final J j;
        try {
          j = read(f);
        } on FormatException {
          continue;
        }
        final p = readTv(j);
        stdout.writeln(
          '$f videos ${p.videos.length} channels ${p.items.whereType<Channel>().length} lists ${p.items.whereType<ListInfo>().length} next ${p.next != null}',
        );
      }
    });
  });
}
