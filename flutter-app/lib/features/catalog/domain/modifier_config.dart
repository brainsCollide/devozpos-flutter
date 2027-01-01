/// Read-only view of a product's modifier configuration, built from the cached
/// catalog (`modifier_groups`, `modifiers`, `product_groups`).
///
/// **Variants vs. add-ons.** The backend has exactly one concept: a *modifier
/// group* linked to a product, with `min_select` / `max_select`. It has no
/// variant entity (no per-variant SKU, price list or stock). The app therefore
/// never invents a "variant" business object. It only derives a *presentation*
/// hint from the group rules ([ModifierGroupConfig.kind]):
///
/// - `min_select >= 1` → [ModifierGroupKind.requiredChoice] (e.g. "Ukuran"),
///   something the cashier must pick before the item can be added;
/// - `min_select == 0` → [ModifierGroupKind.optional] (e.g. "Tambahan").
///
/// Both are sent to the server as `items[].modifiers[]`.
library;

import 'package:devoz_pos/core/errors/app_exception.dart';

enum ModifierGroupKind { requiredChoice, optional }

class ModifierOption {
  const ModifierOption({
    required this.id,
    required this.groupId,
    required this.name,
    required this.price,
  });

  final String id;
  final String groupId;
  final String name;

  /// Integer Rupiah added to the product's base price.
  final int price;
}

class ModifierGroupConfig {
  const ModifierGroupConfig({
    required this.id,
    required this.name,
    required this.minSelect,
    required this.maxSelect,
    required this.options,
  });

  final String id;
  final String name;
  final int minSelect;
  final int maxSelect;

  /// Active options only (inactive modifiers are never offered).
  final List<ModifierOption> options;

  ModifierGroupKind get kind => minSelect >= 1 ? ModifierGroupKind.requiredChoice : ModifierGroupKind.optional;

  bool get isRequired => minSelect >= 1;

  /// Exactly one option may be chosen at a time (radio behaviour).
  bool get isSingleChoice => maxSelect == 1;

  /// The backend accepts a selection count `n` only when `min <= n <= max`.
  bool acceptsCount(int count) => count >= minSelect && count <= maxSelect;

  /// A group the cashier can interact with.
  bool get isSelectable => maxSelect >= 1 && options.isNotEmpty;

  /// False when no legal selection exists (e.g. `min_select` 2 but only one
  /// active option). A product with such a group cannot be ordered.
  bool get isSatisfiable => minSelect <= maxSelect && options.length >= minSelect;

  /// Indonesian rule text shown under the group title.
  String get ruleLabel {
    if (maxSelect <= 0) return 'Tidak dapat dipilih';
    if (minSelect == maxSelect) {
      return minSelect == 1 ? 'Pilih 1 (wajib)' : 'Pilih tepat $minSelect (wajib)';
    }
    if (minSelect == 0) {
      return maxSelect == 1 ? 'Opsional · maksimal 1' : 'Opsional · maksimal $maxSelect';
    }
    return 'Pilih $minSelect sampai $maxSelect (wajib)';
  }
}

class ModifierSelectionIssue {
  const ModifierSelectionIssue({required this.message, this.groupId});

  final String? groupId;
  final String message;

  @override
  String toString() => message;
}

class ModifierSelectionException extends ValidationException {
  const ModifierSelectionException(this.issues) : super('Pilihan modifier tidak valid.');

  final List<ModifierSelectionIssue> issues;

  @override
  String toString() => 'ModifierSelectionException: ${issues.map((e) => e.message).join('; ')}';
}

class ProductConfiguration {
  const ProductConfiguration({
    required this.productId,
    required this.name,
    required this.basePrice,
    required this.active,
    required this.groups,
    this.sku,
    this.imageUrl,
    this.categoryId,
  });

  final String productId;
  final String name;
  final int basePrice;
  final bool active;
  final String? sku;
  final String? imageUrl;
  final String? categoryId;
  final List<ModifierGroupConfig> groups;

  /// Groups the cashier can actually pick from.
  List<ModifierGroupConfig> get selectableGroups => groups.where((g) => g.isSelectable).toList(growable: false);

  bool get hasModifiers => selectableGroups.isNotEmpty;

  /// Groups that make the product impossible to order.
  List<ModifierGroupConfig> get unsatisfiableGroups =>
      groups.where((g) => !g.isSatisfiable).toList(growable: false);

  /// Orderable = active in the catalog and every group has a legal selection.
  bool get isOrderable => active && unsatisfiableGroups.isEmpty;

  /// Why the product cannot be ordered, or null when it can.
  String? get unavailableReason {
    if (!active) return 'Produk tidak aktif.';
    if (unsatisfiableGroups.isNotEmpty) {
      final names = unsatisfiableGroups.map((g) => g.name).join(', ');
      return 'Konfigurasi modifier tidak dapat dipenuhi ($names). Periksa di dashboard owner.';
    }
    return null;
  }

  ModifierOption? optionById(String id) {
    for (final group in groups) {
      for (final option in group.options) {
        if (option.id == id) return option;
      }
    }
    return null;
  }

  ModifierGroupConfig? groupOf(String modifierId) {
    for (final group in groups) {
      if (group.options.any((option) => option.id == modifierId)) return group;
    }
    return null;
  }

  /// Checks a set of selected modifier ids against the backend rules
  /// (`min_select ≤ n ≤ max_select` per linked group, ids must belong to a
  /// linked, active group). Returns every violation, empty when valid.
  List<ModifierSelectionIssue> validateSelection(Iterable<String> selectedIds) {
    final issues = <ModifierSelectionIssue>[];
    final selected = selectedIds.toList();
    final unique = selected.toSet();
    if (unique.length != selected.length) {
      issues.add(const ModifierSelectionIssue(message: 'Modifier yang sama dipilih lebih dari sekali.'));
    }

    for (final id in unique) {
      if (optionById(id) == null) {
        issues.add(ModifierSelectionIssue(message: 'Modifier $id tidak tersedia untuk produk ini.'));
      }
    }

    for (final group in groups) {
      final count = group.options.where((option) => unique.contains(option.id)).length;
      if (!group.acceptsCount(count)) {
        final String message;
        if (count < group.minSelect) {
          message = '${group.name}: pilih minimal ${group.minSelect}.';
        } else if (group.maxSelect <= 0) {
          message = '${group.name}: tidak dapat dipilih.';
        } else {
          message = '${group.name}: pilih maksimal ${group.maxSelect}.';
        }
        issues.add(ModifierSelectionIssue(groupId: group.id, message: message));
      }
    }
    return issues;
  }
}

/// Selection after the cashier taps [optionId] in [group], or `null` when the
/// tap is not allowed because the group's `max_select` is already reached.
///
/// - single choice (`max_select == 1`): tapping selects that option and
///   replaces the previous one; tapping the selected option clears it only
///   when the group is optional (`min_select == 0`);
/// - multiple choice: tapping toggles the option, capped at `max_select`.
///
/// The returned set contains ids of **all** groups (only [group]'s ids change).
Set<String>? toggleOption(ModifierGroupConfig group, Set<String> selected, String optionId) {
  if (!group.options.any((option) => option.id == optionId)) return selected;
  final groupIds = group.options.map((option) => option.id).toSet();
  final inGroup = selected.where(groupIds.contains).toSet();

  if (group.isSingleChoice) {
    final next = {...selected}..removeAll(groupIds);
    if (inGroup.contains(optionId)) {
      return group.isRequired ? {...selected} : next;
    }
    return next..add(optionId);
  }

  if (inGroup.contains(optionId)) return {...selected}..remove(optionId);
  if (inGroup.length >= group.maxSelect) return null;
  return {...selected, optionId};
}
