import 'package:flutter/widgets.dart';

/// What the device around the player can do. This one can do nothing, as in tests. Phone is Android, Desk are the computers.
class Device {
  /// All of yfvp is the small window now, and shows only the picture.
  final small = ValueNotifier<bool>(false);
  final sideways = ValueNotifier<bool>(false);

  /// The small window was closed, instead of made large again.
  void Function()? onClosed;

  /// The system ended the whole screen by itself.
  void Function()? onFullEnded;

  /// Something from another app: an address, or a file with its name.
  void Function(String what, String? name)? onOpen;

  /// Kinds of pictures this device has a part of its own for. Null when any will do.
  List<String>? codecs;

  Future<bool> canSmall() async => false;
  Future<void> setSmall(bool on, Size video) async {}

  /// Whether yfvp becomes small by itself when somebody leaves it.
  void leaving({required bool small, required Size video}) {}
  Future<void> setFull(bool on) async {}
  Future<bool> onWifi() async => true;
  Future<double?> brightness([double? to]) async => null;
  Future<double?> loudness([double? to]) async => null;

  /// Something is being saved. It goes on while other apps are open.
  void busy({required bool on, String title = '', double part = 0}) {}

  /// Out of the way, but not ended.
  Future<bool> home() async => false;
}
