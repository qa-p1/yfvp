import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import 'filters.dart';

class FeaturesPage extends StatelessWidget {
  const FeaturesPage({super.key});

  static const fingers = [
    (Ph.fastForward, 'Hold the video', 'Twice as fast, for as long as you hold'),
    (Ph.lockSimple, 'Hold, then swipe up', 'It stays fast after you let go. Swipe down to end it'),
    (Ph.arrowsHorizontal, 'Hold, then slide sideways', 'A little faster, a little slower'),
    (Ph.handTap, 'Tap twice, left or right', 'Ten seconds back or on. Every further tap adds ten'),
    (Ph.handPointing, 'Tap twice with two fingers', 'The next chapter, or the one before'),
    (
      Ph.handSwipeRight,
      'Slide over the video',
      'Goes through it, with pictures. Away from where you began it gets finer',
    ),
    (Ph.arrowsOut, 'Pinch', 'Fills the screen, and further: up to eight times closer'),
    (Ph.sun, 'Whole screen, left edge', 'Up and down: brightness'),
    (Ph.speakerHigh, 'Whole screen, right edge', 'Up and down: sound'),
    (Ph.arrowUp, 'Swipe up on the video', 'The whole screen. Down again ends it'),
    (Ph.sidebarSimple, 'Whole screen, swipe up', 'Chapters, comments and more beside the video'),
    (Ph.arrowDown, 'Swipe down on the video', 'It becomes small and plays on'),
    (Ph.x, 'Swipe the small player sideways', 'Closes it'),
  ];

  static const groups = [
    (
      'Watching',
      Ph.play,
      [
        'No ads',
        'Up to 4K and 60 pictures a second',
        'Any speed from 0.25 to 4',
        'Sponsors, intros and “subscribe” parts skipped',
        'Chapters with pictures, and the parts others watched most',
        'Chapters, comments and what comes next beside the whole screen',
        'All videos equally loud',
        'Repeat a video, or a part of it',
        'Remembers speed and captions for each channel',
      ],
    ),
    (
      'When you leave',
      Ph.pictureInPicture,
      [
        'Picture in picture',
        'Plays with the screen off',
        'Buttons on the lock screen, headphones and in the car',
        'Listen only, saves data and battery',
        'Sleep timer, also “after this video”',
      ],
    ),
    (
      'Words',
      Ph.closedCaptioning,
      [
        'The whole text beside the video. It follows, and a tap jumps',
        'Search inside a video',
        'Captions in your size, and translated when there are none in your language',
        'Always the original voice, never a dubbed one',
      ],
    ),
    (
      'Your feed',
      Ph.house,
      [
        'Your real YouTube feed, if you sign in',
        'Only your channels, newest first, and it ends',
        'Channel groups',
        'Go on where you stopped',
      ],
    ),
    (
      'Never see',
      Ph.funnel,
      [
        'Shorts',
        'Videos made by AI',
        'Members only, already watched, live',
        'Words and channels you choose',
        'Loud titles become calm ones',
        'Advertising in the comments',
      ],
    ),
    (
      'Finding and keeping',
      Ph.books,
      [
        'Filters that stay: length, age, order',
        'Oldest and most watched on every channel',
        'Paste a link',
        'Open videos as tabs, a queue, playlists',
        'Real dislikes',
        'Save videos for the plane, only on Wi-Fi if you like',
        'Your own files, every format',
      ],
    ),
    (
      'Trust',
      Ph.lock,
      [
        'Shows everything it talks to',
        'Built in public',
        'No server, no counting, no account needed',
        'Sign-in only on Google’s own page',
        'Erase everything with one button',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Blocks(
      title: 'Everything it does',
      children: [
        const YfSection('What your fingers can do'),
        YfCard.rows([for (final (i, t, d) in fingers) YfRow(icon: i, title: t, detail: d, trailing: const SizedBox())]),
        for (final (t, i, l) in groups)
          YfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 7,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    YfBadge(i),
                    Expanded(
                      child: Text(t, style: YfType.title.copyWith(color: p.ink)),
                    ),
                  ],
                ),
                const SizedBox(),
                for (final x in l)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Icon(Ph.check, size: 15, color: p.accentText),
                      ),
                      Expanded(
                        child: Text(x, style: YfType.body.copyWith(color: p.ink)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
