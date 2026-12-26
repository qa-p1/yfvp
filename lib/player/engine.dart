import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// What to play, in the words of a player: either one address with everything in it, or picture and sound apart.
class Source {
  const Source({
    required this.url,
    this.sound,
    this.headers = const {},
    this.start = 0,
    this.rate = 1,
    this.play = true,
    this.language = '',
    this.width = 0,
    this.height = 0,
    this.live = false,
    this.files,
  });
  final String url;
  final String? sound;
  final Map<String, String> headers;
  final double start;
  final double rate;
  final bool play;

  /// Of the original voice, when there are dubbed ones too.
  final String language;

  /// The largest picture wanted. 0 for any.
  final int width;
  final int height;
  final bool live;

  /// Picture and sound of the same video in plain files, for a player that can only go fast with those. Null when there are none.
  final Future<({String picture, String sound})> Function()? files;

  /// The same from another place.
  Source from(double start, {required bool play}) => Source(
    url: url,
    sound: sound,
    headers: headers,
    start: live ? 0 : start,
    rate: rate,
    play: play,
    language: language,
    width: width,
    height: height,
    live: live,
    files: files,
  );
}

/// What the lock screen, the headphones or the small window ask for.
enum Ask { play, pause, toggle, next, previous, forward, back, seek, show, close }

/// Plays one video at a time. There is one for iPhones and one for everything else, and the rest of the app can't tell which.
abstract class Engine {
  final at = ValueNotifier<double>(0);
  final loaded = ValueNotifier<double>(0);
  final length = ValueNotifier<double>(0);
  final playing = ValueNotifier<bool>(false);
  final waiting = ValueNotifier<bool>(false);
  final size = ValueNotifier<Size>(Size.zero);
  final small = ValueNotifier<bool>(false);
  final onTv = ValueNotifier<bool>(false);

  /// The fastest that this video can go here.
  final fastest = ValueNotifier<double>(4);

  void Function()? onEnd;
  void Function(String why)? onError;
  void Function(Ask what, double to)? onAsk;

  Future<void> open(Source s);

  /// What the player itself says about its state, for tool/smoke.py.
  Future<Map<String, String>> facts() async => const {};
  Future<void> play();
  Future<void> pause();
  Future<void> seek(double to, {bool exact = true});
  Future<void> rate(double r);
  Future<void> volume(double v);
  Future<void> limit(int width, int height);
  Future<void> fill(bool on);
  Future<void> close();

  /// Only the sound: the picture is not loaded, or as small as possible.
  Future<void> listen(bool on);

  /// Title and picture for the lock screen.
  Future<void> describe({
    required String title,
    required String channel,
    required String picture,
    Uint8List? bytes,
    bool live = false,
  }) async {}
  Future<void> around({required bool next, required bool previous}) async {}
  Future<void> choices({required bool background, required bool pip, required int jump}) async {}

  /// False on mobile data, where every minute may cost something.
  Future<bool> onWifi() async => true;
  Future<bool> canSmall() async => false;
  Future<void> setSmall(bool on) async {}

  /// True when all of yfvp becomes the small window. An iPhone lifts only the picture out, and the pages stay.
  bool get smallIsAll => false;

  /// Shows the system's list of televisions. False when this device has none.
  Future<bool> tv() async => false;
  Future<double?> brightness([double? to]) async => null;
  Future<double?> loudness([double? to]) async => null;

  /// The person holds the device sideways, whatever the screen shows.
  final sideways = ValueNotifier<bool>(false);

  /// True when the system can carry the picture from the page to the whole screen and back while the screen turns.
  bool get canTurn => false;

  /// Where the picture stands on the page, or null when the page is not open.
  Future<void> turnRest(Rect? rest) async {}

  /// To the whole screen: flies there, and comes back when it has arrived. To the page: only takes hold of the picture.
  /// Answers which way the screen has to turn, or null when it could not.
  Future<String?> turnBegin({required bool full}) async => null;

  /// The page has its new shape. The picture goes to its place there.
  Future<void> turnEnd() async {}

  /// Kinds of pictures this device plays, best first.
  List<String> get codecs;

  /// True when it wants picture and sound in one address.
  bool get wantsOne;

  /// How loud it can get: 1 is as loud as the video, 2 is twice as loud.
  double get loudest => 1;
  Widget view();
  void dispose() {}
}
