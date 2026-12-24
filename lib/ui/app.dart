import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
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
import '../player/apple.dart';
import '../player/ctl.dart';
import '../player/engine.dart';
import '../player/hls.dart';
import '../player/mpv.dart';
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
  }) : web = web ?? Web(),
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
    )..findAgain();
    if (Platform.isIOS) {
      var busy = false;
      saver.addListener(() {
        if (saver.part.isNotEmpty == busy) return;
        busy = !busy;
        unawaited(AppleEngine.busy(busy).catchError((_) {}));
      });
    }
    feeds = Feeds(yt, account, lib, store);
    faces = Faces(yt, lib, store);
    pictures = Pictures(this.web, Directory(p.join(cache.path, 'pictures')));
    ctl = Ctl(
      yt: yt,
      resolver: resolver,
      lib: lib,
      rules: rules,
      web: this.web,
      hls: hls,
      saver: saver,
      account: account,
      makeEngine: engine ?? _engine,
    );
  }

  static Future<App> start() async {
    final data = await getApplicationSupportDirectory(), cache = await getApplicationCacheDirectory();
    final app = App(data: Directory(p.join(data.path, 'yfvp')), cache: cache);
    try {
      await app.account.load();
    } on Object catch (e) {
      debugPrint('account: $e');
    }
    return app;
  }

  final Web web;
  final Store store;
  final Directory cache;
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
  );
  static Future<String?> _readKey() => _safe.read(key: 'google');
  static Future<void> _writeKey(String? v) =>
      v == null ? _safe.delete(key: 'google') : _safe.write(key: 'google', value: v);

  Engine? _apple, _mpv;
  static final onApple = defaultTargetPlatform == TargetPlatform.iOS;

  /// Files that Apple's player reads. Everything else goes to mpv.
  static final _appleFiles = RegExp(r'\.(mp4|m4v|mov|m4a|mp3|aac|wav)$', caseSensitive: false);

  Engine _engine(Video v) =>
      onApple && (v.file == null || _appleFiles.hasMatch(v.file!)) ? _apple ??= AppleEngine() : _mpv ??= MpvEngine();

  Future<void> erase() async {
    ctl.close();
    await account.leave();
    await lib.erase();
    feeds.forget();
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
