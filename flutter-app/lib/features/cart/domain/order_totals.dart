/// Order totals using the same formula as the backend (`lib/totals.ts`,
/// documented in API_INTEGRATION.md §5 `order.create`):
///
/// ```text
/// base      = max(0, subtotal − discount)
/// service   = round(base × serviceBp / 10000)
/// beforeTax = base + service
/// tax       = taxInclusive ? round(beforeTax × taxBp / (10000 + taxBp))
///                          : round(beforeTax × taxBp / 10000)
/// rawTotal  = beforeTax + (taxInclusive ? 0 : tax)
/// total     = round(rawTotal / roundTo) × roundTo
/// ```
///
/// `round` is JavaScript `Math.round` (half rounds up). All values are integer
/// Rupiah and the computation uses integer arithmetic only, so there is no
/// floating-point drift. The server always recomputes totals itself; the
/// local value exists for the cashier's display and local records (backend
/// dependency B-10: push results do not echo totals).
class OrderTotals {
  const OrderTotals({
    required this.subtotal,
    required this.discount,
    required this.base,
    required this.service,
    required this.beforeTax,
    required this.tax,
    required this.taxInclusive,
    required this.rawTotal,
    required this.total,
  });

  factory OrderTotals.compute({
    required int subtotal,
    int discount = 0,
    required int serviceBp,
    required int taxBp,
    required bool taxInclusive,
    required int roundTo,
  }) {
    final base = (subtotal - discount) < 0 ? 0 : subtotal - discount;
    final service = _roundDiv(base * serviceBp, 10000);
    final beforeTax = base + service;
    final tax = taxInclusive
        ? _roundDiv(beforeTax * taxBp, 10000 + taxBp)
        : _roundDiv(beforeTax * taxBp, 10000);
    final rawTotal = beforeTax + (taxInclusive ? 0 : tax);
    final unit = roundTo < 1 ? 1 : roundTo;
    final total = _roundDiv(rawTotal, unit) * unit;
    return OrderTotals(
      subtotal: subtotal,
      discount: discount,
      base: base,
      service: service,
      beforeTax: beforeTax,
      tax: tax,
      taxInclusive: taxInclusive,
      rawTotal: rawTotal,
      total: total,
    );
  }

  final int subtotal;
  final int discount;
  final int base;
  final int service;
  final int beforeTax;
  final int tax;
  final bool taxInclusive;
  final int rawTotal;
  final int total;

  /// Difference introduced by rounding to `roundTo`.
  int get roundingAdjustment => total - rawTotal;

  /// `round(numerator / denominator)` for non-negative integers with
  /// half-up rounding (JavaScript `Math.round`).
  static int _roundDiv(int numerator, int denominator) {
    return (2 * numerator + denominator) ~/ (2 * denominator);
  }
}
