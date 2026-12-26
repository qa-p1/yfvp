import '../core/json.dart';
import '../youtube/extras.dart';

enum HoldSpeed { x15, x2, x3 }

/// Every choice a person can make, with the value it has before they do.
class Settings {
  Settings();

  // Watching
  int quality = 1080;
  int qualityMobile = 720;

  /// What was downloaded last. 0 is only the sound.
  int downloadHeight = 1080;
  bool downloadWifi = false;
  double speed = 1;
  double holdSpeed = 2;
  int jump = 10;
  bool gestures = true;
  bool slideSeek = true;
  bool rotate = true;
  bool pip = true;
  bool background = true;
  bool resume = true;
  bool nextByItself = false;
  bool heat = true;

  /// The time over the video counts down instead of up.
  bool timeLeft = false;
  bool hdr = true;
  bool glow = true;
  bool original = true;
  bool perChannel = true;

  /// Loud videos are turned down to where the others are.
  bool even = true;
  double level = 1;

  // Captions
  bool captions = false;
  String captionLang = 'en';
  double captionSize = 16;
  bool captionBox = true;

  /// YouTube translates them when there are none in that language.
  bool captionInto = false;

  // SponsorBlock
  final Map<PartKind, PartDo> parts = {
    PartKind.sponsor: PartDo.skip,
    PartKind.selfpromo: PartDo.skip,
    PartKind.interaction: PartDo.skip,
    PartKind.intro: PartDo.ask,
    PartKind.outro: PartDo.ask,
    PartKind.preview: PartDo.ask,
    PartKind.music_offtopic: PartDo.ask,
    PartKind.filler: PartDo.off,
  };

  // Never see
  bool noShorts = true;
  bool noAi = true;
  bool noMembers = true;
  bool noWatched = false;
  bool noLive = false;
  bool calmTitles = true;
  bool noSpam = true;

  // Who may be asked
  bool sponsorBlock = true;
  bool dislikes = true;
  bool updates = true;

  // The account
  bool tellWatched = false;
  bool actAsMe = false;

  String look = 'system';
  int? breakEvery;
  int? dayLimit;
  bool welcomed = false;

  J toJson() => {
    'quality': quality,
    'qualityMobile': qualityMobile,
    'downloadHeight': downloadHeight,
    'downloadWifi': downloadWifi,
    'speed': speed,
    'holdSpeed': holdSpeed,
    'jump': jump,
    'gestures': gestures,
    'slideSeek': slideSeek,
    'rotate': rotate,
    'pip': pip,
    'background': background,
    'resume': resume,
    'nextByItself': nextByItself,
    'heat': heat,
    'timeLeft': timeLeft,
    'hdr': hdr,
    'glow': glow,
    'original': original,
    'perChannel': perChannel,
    'even': even,
    'level': level,
    'captions': captions,
    'captionLang': captionLang,
    'captionSize': captionSize,
    'captionBox': captionBox,
    'captionInto': captionInto,
    'parts': {for (final e in parts.entries) e.key.name: e.value.name},
    'noShorts': noShorts,
    'noAi': noAi,
    'noMembers': noMembers,
    'noWatched': noWatched,
    'noLive': noLive,
    'calmTitles': calmTitles,
    'noSpam': noSpam,
    'sponsorBlock': sponsorBlock,
    'dislikes': dislikes,
    'updates': updates,
    'tellWatched': tellWatched,
    'actAsMe': actAsMe,
    'look': look,
    'breakEvery': ?breakEvery,
    'dayLimit': ?dayLimit,
    'welcomed': welcomed,
  };

  void take(Object? o) {
    final m = asMap(o);
    if (m == null) return;
    T get<T>(String k, T old) => switch (m[k]) {
      final T v? => v,
      _ => old,
    };
    double num_(String k, double old, double a, double b) => m[k] is num ? (m[k]! as num).toDouble().clamp(a, b) : old;
    quality = get('quality', quality);
    qualityMobile = get('qualityMobile', qualityMobile);
    downloadHeight = get('downloadHeight', downloadHeight);
    downloadWifi = get('downloadWifi', downloadWifi);
    speed = num_('speed', speed, 0.25, 4);
    holdSpeed = num_('holdSpeed', holdSpeed, 1.25, 4);
    jump = get('jump', jump).clamp(5, 60);
    gestures = get('gestures', gestures);
    slideSeek = get('slideSeek', slideSeek);
    rotate = get('rotate', rotate);
    pip = get('pip', pip);
    background = get('background', background);
    resume = get('resume', resume);
    nextByItself = get('nextByItself', nextByItself);
    heat = get('heat', heat);
    timeLeft = get('timeLeft', timeLeft);
    hdr = get('hdr', hdr);
    glow = get('glow', glow);
    original = get('original', original);
    perChannel = get('perChannel', perChannel);
    even = get('even', even);
    level = num_('level', level, 0, 2);
    captions = get('captions', captions);
    captionLang = get('captionLang', captionLang);
    captionSize = num_('captionSize', captionSize, 10, 40);
    captionBox = get('captionBox', captionBox);
    captionInto = get('captionInto', captionInto);
    for (final e in (asMap(m['parts']) ?? const {}).entries) {
      final k = PartKind.values.where((k) => k.name == e.key).firstOrNull;
      final d = PartDo.values.where((d) => d.name == e.value).firstOrNull;
      if (k != null && d != null) parts[k] = d;
    }
    noShorts = get('noShorts', noShorts);
    noAi = get('noAi', noAi);
    noMembers = get('noMembers', noMembers);
    noWatched = get('noWatched', noWatched);
    noLive = get('noLive', noLive);
    calmTitles = get('calmTitles', calmTitles);
    noSpam = get('noSpam', noSpam);
    sponsorBlock = get('sponsorBlock', sponsorBlock);
    dislikes = get('dislikes', dislikes);
    updates = get('updates', updates);
    tellWatched = get('tellWatched', tellWatched);
    actAsMe = get('actAsMe', actAsMe);
    look = get('look', look);
    breakEvery = get<int?>('breakEvery', null);
    dayLimit = get<int?>('dayLimit', null);
    welcomed = get('welcomed', welcomed);
  }
}

enum PartDo { skip, ask, off }
