import 'dart:convert';

import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/features/catalog/domain/modifier_config.dart';

/// Upper bound for the quantity of one cart line. The backend only documents
/// "positive integer"; this is an app-side guard against typos.
const int maxLineQuantity = 999;

/// Upper bound for an item note. The backend documents no limit; the app caps
/// it so a note can never become an unbounded payload.
const int maxNoteLength = 200;

/// A modifier chosen for a cart line. Name and price are the snapshot shown to
/// the cashier; they are re-validated against the cached catalog when the
/// order is created.
class CartModifier {
  const CartModifier({
    required this.modifierId,
    required this.groupId,
    required this.name,
    required this.price,
  });

  final String modifierId;
  final String groupId;
  final String name;
  final int price;
}

String normalizeNote(String? note) => (note ?? '').trim();

/// One configuration of one product. Two lines are the same line only if the
/// product, the **set** of modifiers and the note are identical.
class CartLine {
  CartLine._({
    required this.key,
    required this.productId,
    required this.name,
    required this.basePrice,
    required this.modifiers,
    required this.qty,
    required this.note,
  });

  factory CartLine.create({
    required String productId,
    required String name,
    required int basePrice,
    Iterable<CartModifier> modifiers = const [],
    int qty = 1,
    String? note,
  }) {
    if (basePrice < 0) throw const ValidationException('Harga produk tidak boleh negatif.');
    if (qty < 1 || qty > maxLineQuantity) {
      throw ValidationException('Jumlah harus antara 1 dan $maxLineQuantity.');
    }
    final cleanNote = normalizeNote(note);
    if (cleanNote.length > maxNoteLength) {
      throw ValidationException('Catatan maksimal $maxNoteLength karakter.');
    }
    final sorted = [...modifiers]..sort((a, b) => a.modifierId.compareTo(b.modifierId));
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i].modifierId == sorted[i - 1].modifierId) {
        throw const ValidationException('Modifier yang sama tidak boleh dipilih dua kali.');
      }
    }
    for (final modifier in sorted) {
      if (modifier.price < 0) throw const ValidationException('Harga modifier tidak boleh negatif.');
    }
    return CartLine._(
      key: buildKey(productId, sorted.map((m) => m.modifierId), cleanNote),
      productId: productId,
      name: name,
      basePrice: basePrice,
      modifiers: List.unmodifiable(sorted),
      qty: qty,
      note: cleanNote,
    );
  }

  /// Identity of a configuration: independent of modifier order and of
  /// surrounding whitespace in the note.
  static String buildKey(String productId, Iterable<String> modifierIds, String note) {
    final ids = modifierIds.toList()..sort();
    return jsonEncode([productId, ids, note]);
  }

  final String key;
  final String productId;
  final String name;

  /// Product price **without** modifiers.
  final int basePrice;

  /// Sorted by modifier id (stable order for keys and payloads).
  final List<CartModifier> modifiers;
  final int qty;
  final String note;

  int get modifiersTotal => modifiers.fold(0, (sum, modifier) => sum + modifier.price);

  /// Price of one unit: base + all selected modifiers (matches the server's
  /// `base + Σ master modifier prices`).
  int get unitPrice => basePrice + modifiersTotal;

  int get lineTotal => unitPrice * qty;

  CartLine withQty(int value) => CartLine.create(
        productId: productId,
        name: name,
        basePrice: basePrice,
        modifiers: modifiers,
        qty: value,
        note: note,
      );

  CartLine withNote(String? value) => CartLine.create(
        productId: productId,
        name: name,
        basePrice: basePrice,
        modifiers: modifiers,
        qty: qty,
        note: value,
      );
}

/// Immutable shopping cart. Every operation returns a new [Cart].
class Cart {
  Cart._(this.lines);

  factory Cart.of(Iterable<CartLine> lines) => Cart._(List.unmodifiable(lines));

  static final Cart empty = Cart._(const []);

  /// Insertion-ordered lines; keys are unique.
  final List<CartLine> lines;

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;

  /// Total number of units across all lines.
  int get itemCount => lines.fold(0, (sum, line) => sum + line.qty);

  int get subtotal => lines.fold(0, (sum, line) => sum + line.lineTotal);

  CartLine? lineByKey(String key) {
    for (final line in lines) {
      if (line.key == key) return line;
    }
    return null;
  }

  int _indexOf(String key) => lines.indexWhere((line) => line.key == key);

  /// Adds [line]; if an identical configuration exists its quantity grows.
  Cart add(CartLine line) {
    final index = _indexOf(line.key);
    if (index < 0) return Cart._(List.unmodifiable([...lines, line]));
    final existing = lines[index];
    final merged = existing.withQty(_clampedSum(existing.qty, line.qty));
    return _replaceAt(index, merged);
  }

  Cart remove(String key) {
    if (_indexOf(key) < 0) return this;
    return Cart._(List.unmodifiable(lines.where((line) => line.key != key)));
  }

  /// Sets the quantity; `qty <= 0` removes the line.
  Cart setQty(String key, int qty) {
    final index = _indexOf(key);
    if (index < 0) return this;
    if (qty <= 0) return remove(key);
    return _replaceAt(index, lines[index].withQty(qty > maxLineQuantity ? maxLineQuantity : qty));
  }

  Cart increment(String key) {
    final line = lineByKey(key);
    return line == null ? this : setQty(key, line.qty + 1);
  }

  Cart decrement(String key) {
    final line = lineByKey(key);
    return line == null ? this : setQty(key, line.qty - 1);
  }

  /// Changes the note. The note is part of a line's identity, so if another
  /// line already has the resulting configuration the two lines are merged.
  Cart updateNote(String key, String? note) {
    final index = _indexOf(key);
    if (index < 0) return this;
    final updated = lines[index].withNote(note);
    if (updated.key == key) return _replaceAt(index, updated);
    final others = [...lines]..removeAt(index);
    final targetIndex = others.indexWhere((line) => line.key == updated.key);
    if (targetIndex < 0) {
      others.insert(index, updated);
      return Cart._(List.unmodifiable(others));
    }
    final target = others[targetIndex];
    others[targetIndex] = target.withQty(_clampedSum(target.qty, updated.qty));
    return Cart._(List.unmodifiable(others));
  }

  Cart clear() => empty;

  Cart _replaceAt(int index, CartLine line) {
    final next = [...lines];
    next[index] = line;
    return Cart._(List.unmodifiable(next));
  }

  static int _clampedSum(int a, int b) {
    final sum = a + b;
    return sum > maxLineQuantity ? maxLineQuantity : sum;
  }
}

extension ProductConfigurationCart on ProductConfiguration {
  /// Builds a cart line after validating [selectedModifierIds] against the
  /// product's modifier groups. Throws [ModifierSelectionException] when the
  /// selection breaks `min_select` / `max_select`, and [ValidationException]
  /// when the product cannot be ordered at all.
  CartLine buildLine({
    required Iterable<String> selectedModifierIds,
    int qty = 1,
    String? note,
  }) {
    final reason = unavailableReason;
    if (reason != null) throw ValidationException(reason);

    final ids = selectedModifierIds.toList();
    final issues = validateSelection(ids);
    if (issues.isNotEmpty) throw ModifierSelectionException(issues);

    final modifiers = <CartModifier>[];
    for (final id in ids) {
      final option = optionById(id)!;
      modifiers.add(
        CartModifier(modifierId: option.id, groupId: option.groupId, name: option.name, price: option.price),
      );
    }
    return CartLine.create(
      productId: productId,
      name: name,
      basePrice: basePrice,
      modifiers: modifiers,
      qty: qty,
      note: note,
    );
  }
}
