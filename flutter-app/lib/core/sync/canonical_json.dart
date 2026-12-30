import 'dart:convert';

/// Deterministic JSON: object keys are sorted recursively and `null` map values
/// are kept (the backend's `canonicalJson` drops `undefined`, which does not
/// exist in JSON). Used for client-side content hashing, never sent to the
/// server — the server computes its own payload hash.
String canonicalJson(Object? value) {
  if (value == null) return 'null';
  if (value is List) {
    return '[${value.map(canonicalJson).join(',')}]';
  }
  if (value is Map) {
    final keys = value.keys.map((key) => key.toString()).toList()..sort();
    final entries = <String>[];
    for (final key in keys) {
      final entry = value[key];
      entries.add('${jsonEncode(key)}:${canonicalJson(entry)}');
    }
    return '{${entries.join(',')}}';
  }
  if (value is double && value == value.roundToDouble() && value.isFinite) {
    // JS serialises 500.0 as 500; match that for cross-language stability.
    return value.toInt().toString();
  }
  return jsonEncode(value);
}
