import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/net_log.dart';
import '../core/store.dart';
import '../core/web.dart';
import '../data/faces.dart';
import '../data/feed.dart';
import '../data/library.dart';
import '../data/rules.dart';
import '../data/saver.dart';
import '../data/talk.dart';
import '../player/apple.dart';
import '../player/ctl.dart';
import '../player/engine.dart';
import '../player/hls.dart';
import '../player/mpv.dart';
import '../system/desk.dart';
import '../system/device.dart';
import '../system/phone.dart';
import '../system/session.dart';
import '../youtube/account.dart';
import '../youtube/models.dart';
import '../youtube/resolver.dart';
import '../youtube/tube.dart';
import '../youtube/youtube.dart';
import 'web_image.dart';

/// All parts of the app, put together once.
class App {
  App({
    required Directory data,
    required this.cache,
    Web? web,
    Engine Function(Video)? engine,
    Future<String?> Function()? readKey,
    Future<void> Function(String?)? writeKey,
    Device? device,
  }) : device = device ?? Device(),
       web = web ?? Web(),
       store = Store(data) {
    lib = Library(store);
    rules = Rules(lib);
    tube = Tube(this.web);
    yt = YouTube(tube);
    resolver = Resolver(tube);
    account = Account(tube, read: readKey ?? _readKey, write: writeKey ?? _writeKey);
    hls = LocalHls(this.web);
    saver = Saver(
      this.web,
      resolver,
      lib,
      Directory(p.join(data.path, 'videos')),
      codecs: () => ctl.engine?.codecs ?? (onApple ? const ['avc1'] : const ['avc1', 'av01']),
      say: (t, {action, run}) => ctl.say(t, action: action, run: run),
      wifi: () => onApple ? AppleEngine.wifi() : this.device.onWifi(),
    )..findAgain();
    if (Platform.isIOS) {
      var busy = false;
      saver.addListener(() {
        if (saver.part.isNotEmpty == busy) return;
        busy = !busy;
        unawaited(AppleEngine.busy(busy).catchError((_) {}));
      });
    }
    if (this.device is Phone) {
      saver.addListener(() {
        final e = saver.part.entries.firstOrNull;
        final all = saver.part.length, one = e == null ? null : lib.saved[e.key]?.video.title;
        this.device.busy(
          on: e != null,
          title: all > 1 ? '$all videos' : one ?? 'yfvp',
          part: all > 0 ? saver.part.values.reduce((a, b) => a + b) / all : 0,
        );
      });
    }
    feeds = Feeds(yt, account, lib, store);
    faces = Faces(yt, lib, store);
    rules.owner = faces.owner;
    talks = Talks(yt, lib);
    pictures = Pictures(this.web, Directory(p.join(cache.path, 'pictures')));
    ctl = Ctl(
      yt: yt,
      resolver: resolver,
      lib: lib,
      rules: rules,
      web: this.web,
      pictures: pictures,
      hls: hls,
      saver: saver,
      account: account,
      makeEngine: engine ?? _engine,
    );
  }

  /// Where everything is kept that this person has. Another folder for a yfvp that is only being tried.
  static Future<Directory> folder() async =>
      Directory(p.join(_own ?? (await getApplicationSupportDirectory()).path, 'yfvp'));
  static final _own = Platform.environment['YFVP_DIR'];

  static Future<App> start() async {
    final own = _own, data = await folder();
    final cache = own == null ? await getApplicationCacheDirectory() : Directory(p.join(own, 'cache'));
    if (Platform.isLinux || own != null) _keyFile = File(p.join(data.path, 'key'));
    final phone = Platform.isAndroid ? Phone() : null;
    final app = App(data: data, cache: cache, device: phone ?? (Desk.here ? Desk(Store(data)) : null));
    // Both at once. Neither needs the other, and the first page waits for them.
    await Future.wait([
      Session.start(cache).timeout(const Duration(seconds: 4), onTimeout: () => null).then((s) => app.session = s),
      app.account.load().catchError((Object e) => debugPrint('account: $e')),
    ]);
    return app;
  }

  final Web web;
  final Store store;
  final Directory cache;
  final Device device;
  Session? session;
  late final Library lib;
  late final Rules rules;
  late final Tube tube;
  late final YouTube yt;
  late final Resolver resolver;
  late final Account account;
  late final LocalHls hls;
  late final Saver saver;
  late final Feeds feeds;
  late final Faces faces;
  late final Talks talks;
  late final Pictures pictures;
  late final Ctl ctl;
  final nav = GlobalKey<NavigatorState>();

  /// Somebody signed in or out.
  final accountChanged = ValueNotifier<int>(0);

  /// Which of the five main pages is open.
  final tab = ValueNotifier<int>(0);

  /// The icon of the page that is open already was tapped again.
  final again = ValueNotifier<int>(0);
  final search = ValueNotifier<String>('');

  NetLog get log => web.log;

  // Without the "this device only" part a backup would carry the key to another phone.
  static const _safe = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
    // The newer keychain is only for apps that somebody paid Apple to sign.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  // Many Linux systems have no safe at all, and asking for one that isn't there ends the whole app. So there the key lies in a file
  // that only its owner can read, the way ssh does it.
  static File? _keyFile;
  static Future<String?> _readKey() async {
    if (_keyFile case final f?) return f.existsSync() ? f.readAsString() : null;
    return _safe.read(key: 'google');
  }

  static Future<void> _writeKey(String? v) async {
    if (_keyFile case final f?) {
      if (v == null) {
        if (f.existsSync()) await f.delete();
        return;
      }
      await f.parent.create(recursive: true);
      await f.writeAsString('');
      await Process.run('chmod', ['600', f.path]);
      await f.writeAsString(v, flush: true);
      return;
    }
    return v == null ? _safe.delete(key: 'google') : _safe.write(key: 'google', value: v);
  }

  Engine? _apple, _mpv;
  static final onApple = defaultTargetPlatform == TargetPlatform.iOS;

  /// Files that Apple's player reads. Everything else goes to mpv.
  static final _appleFiles = RegExp(r'\.(mp4|m4v|mov|m4a|mp3|aac|wav)$', caseSensitive: false);

  Engine _engine(Video v) =>
      onApple && (v.file == null || _appleFiles.hasMatch(v.file!)) ? _apple ??= AppleEngine() : _mpv ??= _mpvEngine();

  MpvEngine _mpvEngine() {
    MediaKit.ensureInitialized();
    return MpvEngine(device: device, session: session, cache: cache);
  }

  Future<void> erase() async {
    ctl.close();
    await account.leave();
    await lib.erase();
    feeds.forget();
    faces.forget();
    talks.forget();
    resolver.forget();
    tube.forgetVisitor();
    for (final d in [saver.dir, pictures.dir]) {
      if (d.existsSync()) await d.delete(recursive: true);
    }
  }

  static App of(BuildContext c) => c.getInheritedWidgetOfExactType<AppScope>()!.app;
}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.app, required super.child});
  final App app;
  @override
  bool updateShouldNotify(AppScope old) => app != old.app;
}

extension AppContext on BuildContext {
  App get app => App.of(this);
}
