/// Something a person is told about in plain words.
class Failure implements Exception {
  const Failure(this.say, {this.why = '', this.kind = Trouble.other});

  final String say;

  /// For the log, never for the screen.
  final String why;
  final Trouble kind;

  static const offline = Failure('No internet right now.', kind: Trouble.offline);

  @override
  String toString() => why.isEmpty ? say : '$say ($why)';
}

enum Trouble {
  offline,

  /// YouTube asks for a break: too many questions from this address.
  breather,

  /// This one video cannot be played: private, removed, members only, not in this country.
  video,
  signIn,
  other,
}
