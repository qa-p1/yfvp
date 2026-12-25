import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../system/desk.dart';
import '../ui/app.dart';
import '../youtube/models.dart';

final trying = Platform.environment.containsKey('YFVP_SMOKE') && Platform.environment.containsKey('YFVP_SMOKE_OUT');

/// Plays one file and writes down what happened, when YFVP_SMOKE names one. tool/smoke.py starts a built yfvp that way, to know
/// that its window opens and its player plays on every system.
void smoke(App app) {
  final ctl = app.ctl, file = Platform.environment['YFVP_SMOKE']!, out = Platform.environment['YFVP_SMOKE_OUT']!;
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  /// Stands still until the script has taken a picture.
  Future<void> show(String what) async {
    final f = File('$out.$what');
    await f.writeAsString('');
    for (var i = 0; i < 150 && f.existsSync(); i++) {
      await wait(100);
    }
  }

  unawaited(() async {
    await wait(800);
    // An id in place of a file: the real way from YouTube to the picture.
    final real = !file.contains('.');
    final from = DateTime.now();
    await ctl.open(
      real ? Video(id: file, title: 'A real one') : Video(id: 'fsmoke', title: 'A moving picture', file: file),
    );
    if (!real) ctl.setRepeat(true);
    final until = DateTime.now().add(const Duration(seconds: 40));
    while (DateTime.now().isBefore(until) && ctl.failure == null && (ctl.at < 2 || ctl.size.isEmpty)) {
      await wait(100);
    }
    final after = DateTime.now().difference(from).inMilliseconds;
    final r = <String, Object?>{
      'at': ctl.at,
      'length': ctl.length,
      'width': ctl.size.width,
      'height': ctl.size.height,
      'failure': ctl.failure == null ? null : '${ctl.failure!.say} ${ctl.failure!.why}',
      'keys': app.session != null,
      'ms': after,
    };
    if (ctl.at < 2) {
      r['playing'] = ctl.playing;
      r['seen'] = '${WidgetsBinding.instance.lifecycleState}';
      // Asked of the player itself. If even that has no answer, it hangs.
      r['facts'] = await ctl.engine?.facts().timeout(
        const Duration(seconds: 5),
        onTimeout: () => {'it': 'does not answer'},
      );
    }
    if (app.device case final Desk d when Platform.environment.containsKey('YFVP_SMOKE_WINDOW')) {
      r['window'] = d.state;
      await show('window');
      ctl.setFull(true);
      await wait(2000);
      r['full'] = d.state;
      await show('full');
      // Straight from the whole screen, like somebody who presses the button there.
      await ctl.engine?.setSmall(true);
      await wait(1200);
      r['small'] = d.state;
      r['smallAt'] = ctl.at;
      await show('small');
      r['smallAtLater'] = ctl.at;
      await ctl.engine?.setSmall(false);
      await wait(1200);
      r['again'] = d.state;
      await show('again');
      ctl.setFull(true);
      await wait(2000);
      ctl.setFull(false);
      // A slow Mac takes seconds for it.
      for (var i = 0; i < 40 && d.state['full'] == true; i++) {
        await wait(200);
      }
      await wait(1000);
      r['after full'] = d.state;
      // Somebody who presses twice, faster than a Mac can follow.
      ctl.setFull(true);
      await wait(300);
      ctl.setFull(false);
      await wait(1500);
      for (var i = 0; i < 40 && d.state['full'] == true; i++) {
        await wait(200);
      }
      await wait(1000);
      r['after a quick look'] = d.state;
      await ctl.engine?.setSmall(true);
      await wait(1200);
      r['second small'] = d.state;
      await ctl.engine?.setSmall(false);
      await wait(1200);
      r['after small'] = d.state;
    }
    await File('$out.new').writeAsString(jsonEncode(r));
    await File('$out.new').rename(out);
  }());
}
