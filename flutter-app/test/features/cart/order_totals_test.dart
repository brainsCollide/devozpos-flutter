import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/features/cart/domain/order_totals.dart';

OrderTotals totals(
  int subtotal, {
  int discount = 0,
  int serviceBp = 0,
  int taxBp = 0,
  bool inclusive = false,
  int roundTo = 1,
}) {
  return OrderTotals.compute(
    subtotal: subtotal,
    discount: discount,
    serviceBp: serviceBp,
    taxBp: taxBp,
    taxInclusive: inclusive,
    roundTo: roundTo,
  );
}

/// Reference written the way the backend formula reads, using JavaScript
/// `Math.round` semantics (`floor(x + 0.5)`).
int jsRound(double x) => (x + 0.5).floor();

int referenceTotal(int subtotal, int discount, int serviceBp, int taxBp, bool inclusive, int roundTo) {
  final base = max(0, subtotal - discount);
  final service = jsRound(base * serviceBp / 10000);
  final beforeTax = base + service;
  final tax = inclusive ? jsRound(beforeTax * taxBp / (10000 + taxBp)) : jsRound(beforeTax * taxBp / 10000);
  final raw = beforeTax + (inclusive ? 0 : tax);
  return jsRound(raw / roundTo) * roundTo;
}

void main() {
  test('matches the documented example (API_INTEGRATION.md §10: 2 × 20.000, service 5 %, tax 10 %, round 100)', () {
    final t = totals(40000, serviceBp: 500, taxBp: 1000, roundTo: 100);
    expect(t.service, 2000);
    expect(t.beforeTax, 42000);
    expect(t.tax, 4200);
    expect(t.rawTotal, 46200);
    expect(t.total, 46200);
    expect(t.roundingAdjustment, 0);
  });

  test('applies rounding to the configured unit', () {
    final t = totals(79000, serviceBp: 500, taxBp: 1000, roundTo: 100);
    expect(t.service, 3950);
    expect(t.tax, 8295);
    expect(t.rawTotal, 91245);
    expect(t.total, 91200);
    expect(t.roundingAdjustment, -45);
  });

  test('inclusive tax is extracted from the price and not added again', () {
    final t = totals(110000, taxBp: 1000, inclusive: true);
    expect(t.tax, 10000);
    expect(t.rawTotal, 110000);
    expect(t.total, 110000);
  });

  test('half values round up like JavaScript Math.round', () {
    expect(totals(150, roundTo: 100).total, 200);
    expect(totals(149, roundTo: 100).total, 100);
    expect(totals(250, roundTo: 100).total, 300);
    expect(totals(1010, serviceBp: 500).service, 51, reason: '50.5 rounds up');
    expect(totals(1001, serviceBp: 500).service, 50);
  });

  test('roundTo below 1 is treated as 1 and zero rates add nothing', () {
    expect(totals(12345, roundTo: 0).total, 12345);
    expect(totals(12345).total, 12345);
    expect(totals(0, serviceBp: 500, taxBp: 1000, roundTo: 100).total, 0);
  });

  test('a discount reduces the base before service and tax, and never goes negative', () {
    final t = totals(100000, discount: 20000, serviceBp: 500, taxBp: 1000);
    expect(t.base, 80000);
    expect(t.service, 4000);
    expect(t.tax, 8400);
    expect(t.total, 92400);
    final over = totals(10000, discount: 50000, serviceBp: 500, taxBp: 1000);
    expect(over.base, 0);
    expect(over.total, 0);
  });

  test('integer arithmetic equals the floating-point reference over many random orders', () {
    final random = Random(20261230);
    for (var i = 0; i < 20000; i++) {
      final subtotal = random.nextInt(5000000);
      final discount = random.nextInt(4) == 0 ? random.nextInt(subtotal + 1) : 0;
      final serviceBp = [0, 250, 500, 1000][random.nextInt(4)];
      final taxBp = [0, 1000, 1100, 1250][random.nextInt(4)];
      final inclusive = random.nextBool();
      final roundTo = [1, 50, 100, 500][random.nextInt(4)];
      final actual = totals(subtotal, discount: discount, serviceBp: serviceBp, taxBp: taxBp, inclusive: inclusive, roundTo: roundTo);
      expect(
        actual.total,
        referenceTotal(subtotal, discount, serviceBp, taxBp, inclusive, roundTo),
        reason: 'subtotal=$subtotal discount=$discount svc=$serviceBp tax=$taxBp incl=$inclusive round=$roundTo',
      );
    }
  });
}
