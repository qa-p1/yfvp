import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'device.dart';

/// Talks to MainActivity.kt.
class Phone extends Device {
  static const _do = MethodChannel('yfvp/phone');
  String _told = '', _busy = '';

  Future<void> start() async {
    _do.setMethodCallHandler((c) async {
      switch (c.method) {
        case 'small':
          small.value = c.arguments == true;
        case 'closed':
          onClosed?.call();
        case 'sideways':
          sideways.value = c.arguments == true;
        case 'open':
          _open(c.arguments);
      }
    });
    codecs = await _do.invokeListMethod<String>('codecs');
    _open(await _do.invokeMethod<Object>('ready'));
  }

  void _open(Object? m) {
    if (m case {'what': final String what}) onOpen?.call(what, m['name'] as String?);
  }

  @override
  Future<bool> canSmall() async => await _do.invokeMethod<bool>('canSmall') ?? false;

  @override
  Future<void> setSmall(bool on, Size video) => _do.invokeMethod<void>(on ? 'small' : 'large');

  @override
  void leaving({required bool small, required Size video}) {
    final s = '$small $video';
    if (s == _told) return;
    _told = s;
    unawaited(
      _do
          .invokeMethod<void>('leave', {'small': small, 'width': video.width.round(), 'height': video.height.round()})
          .catchError((Object e) => debugPrint('phone: $e')),
    );
  }

  @override
  Future<bool> onWifi() async => await _do.invokeMethod<bool>('free') ?? true;
  @override
  Future<double?> brightness([double? to]) => _do.invokeMethod<double>('light', {'to': ?to});
  @override
  Future<double?> loudness([double? to]) => _do.invokeMethod<double>('sound', {'to': ?to});
  @override
  Future<bool> home() async => await _do.invokeMethod<bool>('home') ?? false;

  @override
  void busy({required bool on, String title = '', double part = 0}) {
    final n = (part * 100).round(), s = on ? '$title $n' : '';
    if (s == _busy) return;
    if (_busy.isEmpty) unawaited(_do.invokeMethod<void>('askNotices').catchError((_) {}));
    _busy = s;
    unawaited(_do.invokeMethod<void>('busy', {'on': on, 'title': title, 'part': n}).catchError((_) {}));
  }
}
