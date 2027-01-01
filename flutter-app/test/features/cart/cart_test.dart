import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';

CartModifier mod(String id, int price, {String group = 'g1'}) =>
    CartModifier(modifierId: id, groupId: group, name: 'Mod $id', price: price);

CartLine coffee({List<CartModifier> modifiers = const [], int qty = 1, String? note, int price = 20000}) =>
    CartLine.create(productId: 'coffee', name: 'Kopi Susu', basePrice: price, modifiers: modifiers, qty: qty, note: note);

void main() {
  group('CartLine', () {
    test('unit price is base plus every modifier; line total multiplies by qty', () {
      final line = coffee(modifiers: [mod('large', 5000), mod('shot', 7000)], qty: 3);
      expect(line.modifiersTotal, 12000);
      expect(line.unitPrice, 32000);
      expect(line.lineTotal, 96000);
    });

    test('identity ignores modifier order and surrounding whitespace in the note', () {
      final a = coffee(modifiers: [mod('a', 1), mod('b', 2)], note: ' dingin ');
      final b = coffee(modifiers: [mod('b', 2), mod('a', 1)], note: 'dingin');
      expect(a.key, b.key);
      expect(a.note, 'dingin');
    });

    test('different modifier sets, notes or products have different identities', () {
      final base = coffee();
      expect(coffee(modifiers: [mod('a', 1)]).key, isNot(base.key));
      expect(coffee(note: 'x').key, isNot(base.key));
      expect(
        CartLine.create(productId: 'tea', name: 'Teh', basePrice: 20000).key,
        isNot(base.key),
      );
    });

    test('rejects invalid input', () {
      expect(() => coffee(qty: 0), throwsA(isA<ValidationException>()));
      expect(() => coffee(qty: maxLineQuantity + 1), throwsA(isA<ValidationException>()));
      expect(() => coffee(price: -1), throwsA(isA<ValidationException>()));
      expect(() => coffee(note: 'x' * (maxNoteLength + 1)), throwsA(isA<ValidationException>()));
      expect(() => coffee(modifiers: [mod('a', 1), mod('a', 1)]), throwsA(isA<ValidationException>()));
      expect(() => coffee(modifiers: [mod('a', -5)]), throwsA(isA<ValidationException>()));
    });
  });

  group('Cart', () {
    test('starts empty with zero totals', () {
      expect(Cart.empty.isEmpty, isTrue);
      expect(Cart.empty.itemCount, 0);
      expect(Cart.empty.subtotal, 0);
    });

    test('adding the same configuration increases quantity instead of duplicating', () {
      final cart = Cart.empty.add(coffee(qty: 1)).add(coffee(qty: 2));
      expect(cart.lines, hasLength(1));
      expect(cart.lines.single.qty, 3);
      expect(cart.subtotal, 60000);
    });

    test('same product with different modifiers stays as separate lines', () {
      final cart = Cart.empty
          .add(coffee())
          .add(coffee(modifiers: [mod('large', 5000)]))
          .add(coffee(modifiers: [mod('large', 5000), mod('shot', 7000)]));
      expect(cart.lines, hasLength(3));
      expect(cart.subtotal, 20000 + 25000 + 32000);
      expect(cart.itemCount, 3);
    });

    test('same product and modifiers with different notes stay separate', () {
      final cart = Cart.empty.add(coffee(note: 'less ice')).add(coffee(note: 'no ice')).add(coffee(note: 'less ice'));
      expect(cart.lines, hasLength(2));
      expect(cart.lines.first.qty, 2);
    });

    test('increment, decrement and setQty; reaching zero removes the line', () {
      var cart = Cart.empty.add(coffee());
      final key = cart.lines.single.key;
      cart = cart.increment(key).increment(key);
      expect(cart.lines.single.qty, 3);
      cart = cart.decrement(key);
      expect(cart.lines.single.qty, 2);
      cart = cart.setQty(key, 7);
      expect(cart.lines.single.qty, 7);
      cart = cart.setQty(key, 1).decrement(key);
      expect(cart.isEmpty, isTrue);
    });

    test('setQty is capped and ignores unknown keys', () {
      var cart = Cart.empty.add(coffee());
      final key = cart.lines.single.key;
      expect(cart.setQty(key, 100000).lines.single.qty, maxLineQuantity);
      expect(cart.setQty('nope', 5).lines.single.qty, 1);
      expect(cart.increment('nope'), same(cart));
    });

    test('remove deletes only the targeted configuration', () {
      final plain = coffee();
      final large = coffee(modifiers: [mod('large', 5000)]);
      final cart = Cart.empty.add(plain).add(large).remove(plain.key);
      expect(cart.lines.single.key, large.key);
      expect(cart.remove('nope').lines, hasLength(1));
    });

    test('updating a note changes the line identity and merges with an equal line', () {
      final a = coffee(note: 'a', qty: 2);
      final b = coffee(note: 'b', qty: 3);
      var cart = Cart.empty.add(a).add(b);
      cart = cart.updateNote(a.key, 'b');
      expect(cart.lines, hasLength(1));
      expect(cart.lines.single.note, 'b');
      expect(cart.lines.single.qty, 5);

      final solo = Cart.empty.add(coffee(note: 'x'));
      final renamed = solo.updateNote(solo.lines.single.key, '  y ');
      expect(renamed.lines.single.note, 'y');
      expect(renamed.lines.single.qty, 1);
    });

    test('subtotal and item count across mixed lines', () {
      final cart = Cart.empty
          .add(coffee(modifiers: [mod('large', 5000)], qty: 2))
          .add(CartLine.create(productId: 'tea', name: 'Teh', basePrice: 15000, qty: 3));
      expect(cart.itemCount, 5);
      expect(cart.subtotal, 2 * 25000 + 3 * 15000);
    });

    test('merging is capped at the maximum line quantity', () {
      final cart = Cart.empty.add(coffee(qty: 990)).add(coffee(qty: 50));
      expect(cart.lines.single.qty, maxLineQuantity);
    });

    test('operations never mutate the previous cart', () {
      final first = Cart.empty.add(coffee());
      final second = first.increment(first.lines.single.key);
      expect(first.lines.single.qty, 1);
      expect(second.lines.single.qty, 2);
      expect(() => first.lines.add(coffee()), throwsA(isA<UnsupportedError>()));
    });

    test('clear returns an empty cart', () {
      expect(Cart.empty.add(coffee()).clear().isEmpty, isTrue);
    });
  });
}
