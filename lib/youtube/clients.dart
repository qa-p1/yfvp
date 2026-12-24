import '../core/json.dart';

/// How the app introduces itself to YouTube. When YouTube changes something, usually only these words have to change, so
/// they can also come from a small file in yfvp's own repository, without a new app.
class Client {
  const Client({
    required this.name,
    required this.id,
    required this.version,
    required this.agent,
    this.more = const {},
  });
  final String name;
  final String id;
  final String version;
  final String agent;
  final Map<String, Object> more;

  J context({String? visitor, String country = 'US'}) => {
    'clientName': name,
    'clientVersion': version,
    'hl': 'en',
    'gl': country,
    'utcOffsetMinutes': 0,
    ...more,
    'visitorData': ?visitor,
  };

  Client patched(Object? o) {
    final m = asMap(o);
    if (m == null) return this;
    final v = asStr(m['version']), a = asStr(m['agent']);
    return Client(
      name: name,
      id: id,
      version: v != null && RegExp(r'^[\w.]{1,40}$').hasMatch(v) ? v : version,
      agent: a != null && a.length < 300 && !a.contains('\n') ? a : agent,
      more: more,
    );
  }
}

const _browser = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:145.0) Gecko/20100101 Firefox/145.0';

class Clients {
  const Clients({this.web = _web, this.tv = _tv, this.players = _players});

  /// Lists, search, comments.
  final Client web;

  /// The only one that Google's sign-in with a code works for.
  final Client tv;

  /// They hand out plain addresses of the video. In the order they are tried.
  final List<Client> players;

  static const _web = Client(name: 'WEB', id: '1', version: '2.20261019.01.00', agent: _browser);
  static const _tv = Client(
    name: 'TVHTML5',
    id: '7',
    version: '7.20261015.16.00',
    agent: 'Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version',
  );
  static const _players = [
    Client(
      name: 'VISIONOS',
      id: '101',
      version: '1.04',
      agent: 'com.google.visionos.youtube/1.04(RealityDevice17,1; U; CPU visionOS 26_6_0 like Mac OS X; US)',
      more: {
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'osName': 'visionOS',
        'osVersion': '26.6.0.23O770',
        'platform': 'MOBILE',
        'clientScreen': 'WATCH',
      },
    ),
    Client(
      name: 'IOS',
      id: '5',
      version: '21.03.1',
      agent: 'com.google.ios.youtube/21.03.1 (iPhone16,2; U; CPU iOS 18_2 like Mac OS X;)',
      more: {'deviceMake': 'Apple', 'deviceModel': 'iPhone16,2', 'osName': 'iPhone', 'osVersion': '18.2.22C152'},
    ),
    Client(
      name: 'ANDROID_VR',
      id: '28',
      version: '1.65.10',
      agent: 'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
      more: {
        'deviceMake': 'Oculus',
        'deviceModel': 'Quest 3',
        'osName': 'Android',
        'osVersion': '12L',
        'androidSdkVersion': 32,
      },
    ),
  ];

  /// Takes versions, names and the order from the file in the repository. It can never bring in an address.
  Clients patched(Object? o) {
    final m = asMap(o), c = asMap(m?['clients']);
    if (m == null || m['schema'] != 1 || c == null) return this;
    var list = [for (final p in players) p.patched(c[p.name])];
    final order = asList(m['order']).whereType<String>().toList();
    if (order.isNotEmpty) {
      int at(Client x) => order.contains(x.name) ? order.indexOf(x.name) : order.length;
      list = [...list]..sort((a, b) => at(a).compareTo(at(b)));
    }
    return Clients(web: web.patched(c['WEB']), tv: tv.patched(c['TVHTML5']), players: list);
  }
}
