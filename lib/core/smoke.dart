import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../player/ctl.dart';
import '../youtube/models.dart';

final trying = Platform.environment.containsKey('YFVP_SMOKE') && Platform.environment.containsKey('YFVP_SMOKE_OUT');

/// Plays one file and writes down what happened, when YFVP_SMOKE names one. tool/smoke.py starts a built yfvp that way, to know
/// that its window opens and its player plays on every system.
void smoke(Ctl ctl) {
  final file = Platform.environment['YFVP_SMOKE']!, out = Platform.environment['YFVP_SMOKE_OUT']!;
  unawaited(() async {
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await ctl.open(Video(id: 'fsmoke', title: 'A moving picture', file: file));
    final until = DateTime.now().add(const Duration(seconds: 40));
    while (DateTime.now().isBefore(until) && ctl.failure == null && (ctl.at < 2 || ctl.size.isEmpty)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await File('$out.new').writeAsString(
      jsonEncode({
        'at': ctl.at,
        'length': ctl.length,
        'width': ctl.size.width,
        'height': ctl.size.height,
        'failure': ctl.failure == null ? null : '${ctl.failure!.say} ${ctl.failure!.why}',
      }),
    );
    await File('$out.new').rename(out);
  }());
}
