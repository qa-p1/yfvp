/// Small helpers for reading answers whose shape can change any day: every one of them returns null instead of throwing.
library;

typedef J = Map<String, Object?>;

J? asMap(Object? o) => o is Map<String, Object?> ? o : null;
List<Object?> asList(Object? o) => o is List ? o.cast<Object?>() : const [];
String? asStr(Object? o) => o is String ? o : null;
int? asInt(Object? o) => switch (o) {
  final num n => n.toInt(),
  final String s => int.tryParse(s),
  _ => null,
};

/// `dig(o, ['a', 0, 'b'])` is `o['a'][0]['b']`, or null when any step is missing.
Object? dig(Object? o, List<Object> path) {
  for (final p in path) {
    if (p is int) {
      if (o is! List || p >= o.length) return null;
      o = o[p];
    } else {
      if (o is! Map) return null;
      o = o[p];
    }
  }
  return o;
}

/// The first value under [key], depth first, in the order of the answer.
Object? find(Object? o, String key, [bool Function(Object? v)? test]) {
  if (o is Map) {
    if (o.containsKey(key) && (test == null || test(o[key]))) return o[key];
    for (final v in o.values) {
      final r = find(v, key, test);
      if (r != null) return r;
    }
  } else if (o is List) {
    for (final v in o) {
      final r = find(v, key, test);
      if (r != null) return r;
    }
  }
  return null;
}

/// Every value under [key], in the order of the answer. Does not look inside a match.
List<Object?> findAll(Object? o, String key, [List<Object?>? into]) {
  final out = into ?? [];
  if (o is Map) {
    for (final e in o.entries) {
      if (e.key == key) {
        out.add(e.value);
      } else {
        findAll(e.value, key, out);
      }
    }
  } else if (o is List) {
    for (final v in o) {
      findAll(v, key, out);
    }
  }
  return out;
}

/// YouTube writes a text in four ways.
String? textOf(Object? o) {
  if (o is String) return o;
  if (o is! Map) return null;
  if (o['simpleText'] case final String s) return s;
  if (o['content'] case final String s) return s;
  if (o['runs'] case final List<Object?> runs) return runs.map((r) => asStr(asMap(r)?['text']) ?? '').join();
  return null;
}
