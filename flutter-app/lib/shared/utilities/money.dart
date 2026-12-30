/// Formats integer Rupiah as `Rp 1.200.000` (Indonesian thousands separator).
String formatRupiah(int amount) {
  final negative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return '${negative ? '-' : ''}Rp $buffer';
}

/// Compact Rupiah for tight stat tiles: `Rp 1,2 jt`, `Rp 850 rb`.
String formatRupiahCompact(int amount) {
  final negative = amount < 0;
  final value = amount.abs();
  final prefix = negative ? '-' : '';
  if (value < 1000000) return formatRupiah(amount);
  final millions = value / 1000000;
  final text = millions.toStringAsFixed(millions >= 100 ? 0 : 1).replaceAll('.', ',');
  return '${prefix}Rp $text jt';
}

/// Basis points where `1000` = 10% (backend stores `service_bp` / `tax_bp`).
String formatBasisPointsAsPercent(int basisPoints) {
  final percent = basisPoints / 100;
  final text = percent == percent.roundToDouble()
      ? percent.toStringAsFixed(0)
      : percent.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return '$text%';
}
