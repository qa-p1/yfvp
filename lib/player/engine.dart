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
}

/// What the lock screen, the headphones or the small window ask for.
enum Ask { play, pause, toggle, next, previous, forward, back, seek, show }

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

  void Function()? onEnd;
  void Function(String why)? onError;
  void Function(Ask what, double to)? onAsk;

  Future<void> open(Source s);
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

  /// Shows the system's list of televisions. False when this device has none.
  Future<bool> tv() async => false;
  Future<double?> brightness([double? to]) async => null;
  Future<double?> loudness([double? to]) async => null;

  /// Kinds of pictures this device plays, best first.
  List<String> get codecs;

  /// True when it wants picture and sound in one address.
  bool get wantsOne;

  /// How loud it can get: 1 is as loud as the video, 2 is twice as loud.
  double get loudest => 1;
  Widget view();
  void dispose() {}
}
