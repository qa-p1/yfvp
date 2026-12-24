import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/failure.dart';
import '../data/bring.dart';
import '../ui/app.dart';
import '../ui/sheets.dart';
import 'filters.dart';

class BringPage extends StatefulWidget {
  const BringPage({super.key});
  @override
  State<BringPage> createState() => _BringPageState();
}

class _BringPageState extends State<BringPage> {
  bool _busy = false;

  Future<void> _pick() async {
    final app = context.app;
    setState(() => _busy = true);
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final said = <String>[];
      for (final f in files) {
        final b = bring(f.name, await File(f.path!).readAsBytes());
        app.lib.takeEverything(b.toYfvp(), withSettings: b.own != null);
        said.add(b.own != null ? 'everything from your other yfvp' : b.says);
      }
      app.lib.set((s) => s.welcomed = true);
      app.ctl.say('Here now: ${said.join(', ')}.');
    } on Failure catch (e) {
      app.ctl.say(e.say);
    } on Object catch (e) {
      debugPrint('bring: $e');
      app.ctl.say('This file did not open.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.yf;
    Widget from(String name, String how) =>
        YfRow(icon: Ph.fileArrowDown, title: name, detail: how, trailing: const SizedBox());
    return Blocks(
      title: 'Bring a file',
      children: [
        Text('Your channels, without an account.', style: YfType.headline.copyWith(color: c.ink)),
        Text(
          'yfvp reads the file here, on this device. It never leaves it. What you already have stays.',
          style: YfType.body.copyWith(color: c.inkSoft),
        ),
        YfPrimaryButton(label: 'Pick the file', icon: Ph.file, busy: _busy, onTap: _pick),
        const YfSection('Where it comes from'),
        YfCard.rows([
          from('YouTube', 'takeout.google.com, only “YouTube”. Take the zip as it is'),
          from('NewPipe', 'Channels, the three dots, Export to'),
          from('LibreTube', 'Settings, Backup & restore'),
          from('FreeTube', 'Settings, Data, Export'),
          from('Another yfvp', 'You, “Take everything with you”'),
        ]),
        YfQuietButton(
          label: 'Open Google Takeout',
          icon: Ph.globe,
          onPage: true,
          onTap: () => openOutside(Uri.https('takeout.google.com', '/settings/takeout/custom/youtube')),
        ),
      ],
    );
  }
}

/// One file with channels, playlists, history, rules and settings. The key to a Google account is never in it.
Future<void> takeEverything(BuildContext context) async {
  final app = context.app;
  final box = context.findRenderObject() as RenderBox?;
  final where = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  final d = DateTime.now();
  final name = 'yfvp ${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.json';
  final f = File(p.join((await getTemporaryDirectory()).path, name));
  await f.writeAsString(jsonEncode(app.lib.everything()));
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(f.path, mimeType: 'application/json')],
      sharePositionOrigin: where,
    ),
  );
}
