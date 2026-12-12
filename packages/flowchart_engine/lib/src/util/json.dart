import 'dart:convert';

/// A malformed JSON shape: wrong type, missing required key. [path] is a
/// JSON-pointer-like location such as `nodes[3].x`.
class FormatProblem implements Exception {
  FormatProblem(this.path, this.message);
  final String path;
  final String message;

  @override
  String toString() => '$path: $message';
}

/// Rounds to 3 decimals and returns an `int` when the result is whole, so the
/// canonical text has no `.0` and no `-0`.
num canonicalNumber(double v) {
  if (!v.isFinite) throw ArgumentError.value(v, 'v', 'must be finite');
  final r = (v * 1000).round() / 1000;
  if (r == r.truncateToDouble()) {
    final i = r.truncate();
    return i == 0 ? 0 : i;
  }
  return r;
}

/// Typed access to a decoded JSON object, with path tracking for errors.
class JsonReader {
  JsonReader(this.map, this.path);

  factory JsonReader.root(Object? value, [String path = r'$']) {
    if (value is Map<String, Object?>) return JsonReader(value, path);
    throw FormatProblem(path, 'expected an object');
  }

  final Map<String, Object?> map;
  final String path;

  String _at(String key) => '$path.$key';

  bool has(String key) => map.containsKey(key);

  String string(String key) {
    final v = map[key];
    if (v is String) return v;
    throw FormatProblem(_at(key), v == null ? 'is required' : 'expected a string');
  }

  String? optString(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is String) return v;
    throw FormatProblem(_at(key), 'expected a string');
  }

  double number(String key) {
    final v = map[key];
    if (v is num) return v.toDouble();
    throw FormatProblem(_at(key), v == null ? 'is required' : 'expected a number');
  }

  double? optNumber(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is num) return v.toDouble();
    throw FormatProblem(_at(key), 'expected a number');
  }

  int integer(String key) {
    final v = map[key];
    if (v is int) return v;
    if (v is double && v == v.truncateToDouble()) return v.toInt();
    throw FormatProblem(_at(key), v == null ? 'is required' : 'expected an integer');
  }

  int? optInteger(String key) => map[key] == null ? null : integer(key);

  bool optBool(String key, {bool fallback = false}) {
    final v = map[key];
    if (v == null) return fallback;
    if (v is bool) return v;
    throw FormatProblem(_at(key), 'expected true or false');
  }

  JsonReader? optObject(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is Map<String, Object?>) return JsonReader(v, _at(key));
    throw FormatProblem(_at(key), 'expected an object');
  }

  /// A list of objects; absent means empty.
  List<JsonReader> objects(String key) {
    final v = map[key];
    if (v == null) return const [];
    if (v is! List<Object?>) throw FormatProblem(_at(key), 'expected a list');
    return [
      for (var i = 0; i < v.length; i++)
        if (v[i] is Map<String, Object?>) JsonReader(v[i]! as Map<String, Object?>, '${_at(key)}[$i]') else throw FormatProblem('${_at(key)}[$i]', 'expected an object')
    ];
  }

  List<String> strings(String key) {
    final v = map[key];
    if (v == null) return const [];
    if (v is! List<Object?>) throw FormatProblem(_at(key), 'expected a list');
    return [
      for (var i = 0; i < v.length; i++)
        if (v[i] is String) v[i]! as String else throw FormatProblem('${_at(key)}[$i]', 'expected a string')
    ];
  }

  /// A free-form JSON object kept as is (extension data).
  Map<String, Object?> rawObject(String key) {
    final v = map[key];
    if (v == null) return const {};
    if (v is Map<String, Object?>) return deepCopyJson(v)! as Map<String, Object?>;
    throw FormatProblem(_at(key), 'expected an object');
  }

  /// Keys not in [known], with their values, so a newer writer's additive
  /// fields survive a round trip through an older reader.
  Map<String, Object?> unknown(Set<String> known) => {
        for (final e in map.entries)
          if (!known.contains(e.key)) e.key: deepCopyJson(e.value),
      };
}

/// Deep copy of decoded JSON (maps, lists, scalars).
Object? deepCopyJson(Object? v) {
  if (v is Map<String, Object?>) return {for (final e in v.entries) e.key: deepCopyJson(e.value)};
  if (v is List<Object?>) return [for (final e in v) deepCopyJson(e)];
  return v;
}

/// Deep equality for decoded JSON values. Numbers compare by value, so `1`
/// equals `1.0`.
bool jsonEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map<String, Object?> && b is Map<String, Object?>) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key) || !jsonEquals(e.value, b[e.key])) return false;
    }
    return true;
  }
  if (a is List<Object?> && b is List<Object?>) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b;
  return a == b;
}

/// Serializes [value] with keys sorted by code point at every level and no
/// whitespace. Numbers must already be canonical (see [canonicalNumber]).
String canonicalJson(Object? value) {
  final b = StringBuffer();
  _write(b, value);
  return b.toString();
}

void _write(StringBuffer b, Object? v) {
  if (v == null) {
    b.write('null');
  } else if (v is bool) {
    b.write(v ? 'true' : 'false');
  } else if (v is int) {
    b.write(v);
  } else if (v is double) {
    b.write(canonicalNumber(v));
  } else if (v is String) {
    b.write(jsonEncode(v));
  } else if (v is List<Object?>) {
    b.write('[');
    for (var i = 0; i < v.length; i++) {
      if (i > 0) b.write(',');
      _write(b, v[i]);
    }
    b.write(']');
  } else if (v is Map<String, Object?>) {
    final keys = v.keys.toList()..sort();
    b.write('{');
    var first = true;
    for (final k in keys) {
      if (!first) b.write(',');
      first = false;
      b.write(jsonEncode(k));
      b.write(':');
      _write(b, v[k]);
    }
    b.write('}');
  } else {
    throw ArgumentError('not a JSON value: ${v.runtimeType}');
  }
}
