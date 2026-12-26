import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/smoke.dart';
import 'pages/start.dart';
import 'system/desk.dart';
import 'system/linux_entry.dart';
import 'system/phone.dart';
import 'system/single.dart';
import 'ui/app.dart';
import 'ui/arrivals.dart';
import 'ui/brand.dart';
import 'ui/keyboard_away.dart';
import 'ui/shell.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Two of them would write the same files. The second one hands over what it was opened with, and leaves.
  final given = args.where((a) => !a.startsWith('--')).toList();
  SingleCopy? single;
  if (Desk.here) {
    single = await SingleCopy.claim((await App.folder()).path, given);
    if (single == null) exit(0);
  }
  // An iPhone has its own player, and only wakes the other one for a file that needs it.
  if (!Platform.isIOS) MediaKit.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final app = await App.start();
  if (trying) app.lib.set((s) => s.welcomed = true);
  runApp(Yfvp(app));
  app.device.onOpen = (what, name) => unawaited(arrive(app, [what], name: name));
  switch (app.device) {
    case final Phone p:
      unawaited(p.start().catchError((Object e) => debugPrint('phone: $e')));
    case final Desk d:
      d.beforeEnd = () async {
        app.ctl.close();
        app.lib
          ..settle()
          ..save();
        await app.store.flush();
        await d.store.flush();
      };
      d.onFullEnded = () => app.ctl.setFull(false);
      d.start();
      single?.onArgs = (l) {
        d.show();
        unawaited(arrive(app, l));
      };
      if (given.isNotEmpty) unawaited(arrive(app, given));
      if (Platform.isLinux && !trying) unawaited(registerOnLinux());
  }
  if (trying) smoke(app);
}

class Yfvp extends StatefulWidget {
  const Yfvp(this.app, {super.key});
  final App app;
  @override
  State<Yfvp> createState() => _YfvpState();
}

class _YfvpState extends State<Yfvp> {
  App get app => widget.app;
  final _observers = <NavigatorObserver>[KeyboardAwayOnPages()];
  final _light = lookOf(yfvp.light), _dark = lookOf(yfvp.dark);
  late String _look = app.lib.settings.look;
  late bool _in = app.lib.settings.welcomed;

  @override
  void initState() {
    super.initState();
    app.lib.addListener(_changed);
  }

  @override
  void dispose() {
    app.lib.removeListener(_changed);
    super.dispose();
  }

  /// The library changes with every like and every video. Only these two choices are about the whole app.
  void _changed() {
    final s = app.lib.settings;
    if (s.look == _look && s.welcomed == _in) return;
    setState(() {
      _look = s.look;
      _in = s.welcomed;
    });
  }

  @override
  Widget build(BuildContext context) => AppScope(
    app: app,
    child: MaterialApp(
      title: 'yfvp',
      navigatorObservers: _observers,
      debugShowCheckedModeBanner: false,
      theme: _light,
      darkTheme: _dark,
      themeMode: switch (_look) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      // The clock and the battery are dark on light, and light on dark. Over a video on the whole screen they are hidden.
      builder: (context, child) => AnnotatedRegion(
        value: Theme.of(context).brightness == Brightness.dark
            ? SystemUiOverlayStyle.light.copyWith(systemNavigationBarColor: Colors.transparent)
            : SystemUiOverlayStyle.dark.copyWith(systemNavigationBarColor: Colors.transparent),
        child: KeyboardAway(child: child!),
      ),
      home: _in ? const Shell() : const StartPage(),
    ),
  );
}
