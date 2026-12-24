import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:yf_kit/yf_kit.dart';

import 'pages/start.dart';
import 'ui/app.dart';
import 'ui/brand.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final app = await App.start();
  runApp(Yfvp(app));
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
        debugShowCheckedModeBanner: false,
        theme: yfTheme(yfvp.light),
        darkTheme: yfTheme(yfvp.dark),
        themeMode: switch (app.lib.settings.look) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        },
        home: app.lib.settings.welcomed ? const Shell() : const StartPage(),
      ),
    ),
  );
}
