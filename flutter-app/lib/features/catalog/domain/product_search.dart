/// Case-insensitive product search over name and SKU.
///
/// The query is split on whitespace and **every** token must appear in the
/// product's `name` or `sku`. An empty query matches everything.
bool matchesProductQuery({required String name, String? sku, required String query}) {
  final tokens = query.toLowerCase().split(RegExp(r'\s+')).where((token) => token.isNotEmpty);
  if (tokens.isEmpty) return true;
  final haystack = '${name.toLowerCase()} ${(sku ?? '').toLowerCase()}';
  return tokens.every(haystack.contains);
}
