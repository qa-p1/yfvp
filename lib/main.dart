import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/smoke.dart';
import 'pages/start.dart';
import 'ui/app.dart';
import 'ui/brand.dart';
import 'ui/keyboard_away.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final app = await App.start();
  if (trying) app.lib.set((s) => s.welcomed = true);
  runApp(Yfvp(app));
  if (trying) smoke(app.ctl);
}

class Yfvp extends StatelessWidget {
  const Yfvp(this.app, {super.key});
  final App app;

  @override
  Widget build(BuildContext context) => AppScope(
    app: app,
    child: ListenableBuilder(
      listenable: app.lib,
      builder: (context, _) => MaterialApp(
        title: 'yfvp',
        navigatorObservers: [KeyboardAwayOnPages()],
        debugShowCheckedModeBanner: false,
        theme: lookOf(yfvp.light),
        darkTheme: lookOf(yfvp.dark),
        themeMode: switch (app.lib.settings.look) {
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
        home: app.lib.settings.welcomed ? const Shell() : const StartPage(),
      ),
    ),
  );
}
