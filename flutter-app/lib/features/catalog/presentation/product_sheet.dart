import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/features/cart/application/cart_controller.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';
import 'package:devoz_pos/features/catalog/application/catalog_providers.dart';
import 'package:devoz_pos/features/catalog/domain/modifier_config.dart';
import 'package:devoz_pos/features/catalog/presentation/menu_screen.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/utilities/money.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/empty_state.dart';
import 'package:devoz_pos/shared/widgets/inline_notice.dart';
import 'package:devoz_pos/shared/widgets/status_pill.dart';

Future<void> showProductSheet(BuildContext context, String productId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (sheetContext) => ProductSheet(productId: productId),
  );
}

/// Product details, modifier selection (enforcing each group's
/// `min_select` / `max_select`), quantity and note, then "add to cart".
class ProductSheet extends ConsumerStatefulWidget {
  const ProductSheet({super.key, required this.productId});

  final String productId;

  @override
  ConsumerState<ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends ConsumerState<ProductSheet> {
  final TextEditingController _note = TextEditingController();
  Set<String> _selected = <String>{};
  int _qty = 1;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(productConfigurationProvider(widget.productId));
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: config.when(
          loading: () => const SizedBox(height: 220, child: Center(child: CircularProgressIndicator())),
          error: (error, stackTrace) => const SizedBox(
            height: 260,
            child: Center(
              child: EmptyState(
                icon: Icons.error_outline_rounded,
                title: 'Produk tidak dapat dibuka',
                message: 'Terjadi kesalahan saat membaca data produk.',
              ),
            ),
          ),
          data: (product) {
            if (product == null) {
              return const SizedBox(
                height: 260,
                child: Center(
                  child: EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'Produk tidak ditemukan',
                    message: 'Produk ini sudah tidak ada di katalog perangkat.',
                  ),
                ),
              );
            }
            return _buildContent(context, product);
          },
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, ProductConfiguration product) {
    final issues = product.validateSelection(_selected);
    final blockedReason = product.unavailableReason;
    final modifiersTotal = _selected.fold<int>(0, (sum, id) => sum + (product.optionById(id)?.price ?? 0));
    final unit = product.basePrice + modifiersTotal;
    final canAdd = blockedReason == null && issues.isEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(width: 88, height: 88, child: ProductImage(url: product.imageUrl)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(product.name, style: context.text.titleLarge),
                          const SizedBox(height: 4),
                          Text(
                            formatRupiah(product.basePrice),
                            style: context.text.titleMedium?.copyWith(color: DevozPalette.primary),
                          ),
                          if (product.sku != null && product.sku!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              'SKU ${product.sku}',
                              style: context.text.bodySmall?.copyWith(color: DevozPalette.inkSoft),
                            ),
                          ],
                          const SizedBox(height: 8),
                          StatusPill(
                            label: product.isOrderable ? 'Tersedia' : 'Tidak tersedia',
                            dense: true,
                            foreground: product.isOrderable
                                ? context.statusColors.onSuccessContainer
                                : context.colors.onErrorContainer,
                            background: product.isOrderable
                                ? context.statusColors.successContainer
                                : context.colors.errorContainer,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (blockedReason != null) ...[
                  const SizedBox(height: 14),
                  InlineNotice(message: blockedReason, tone: NoticeTone.danger, icon: Icons.block_rounded),
                ],
                for (final group in product.selectableGroups) ...[
                  const SizedBox(height: 20),
                  _GroupSection(
                    group: group,
                    selected: _selected,
                    onTap: (optionId) => _onOptionTap(group, optionId),
                  ),
                ],
                const SizedBox(height: 20),
                TextField(
                  controller: _note,
                  maxLength: maxNoteLength,
                  maxLines: 2,
                  minLines: 1,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Catatan item (opsional)',
                    hintText: 'Contoh: less sugar, tanpa es',
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          decoration: const BoxDecoration(
            color: DevozPalette.surface,
            border: Border(top: BorderSide(color: DevozPalette.outlineSoft)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                IconButton.outlined(
                  tooltip: 'Kurangi',
                  onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                  icon: const Icon(Icons.remove_rounded),
                ),
                SizedBox(
                  width: 44,
                  child: Text('$_qty', textAlign: TextAlign.center, style: context.text.titleMedium),
                ),
                IconButton.outlined(
                  tooltip: 'Tambah',
                  onPressed: _qty < maxLineQuantity ? () => setState(() => _qty++) : null,
                  icon: const Icon(Icons.add_rounded),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: AppButton(
                    label: 'Tambah · ${formatRupiah(unit * _qty)}',
                    onPressed: canAdd ? () => _add(product) : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _onOptionTap(ModifierGroupConfig group, String optionId) {
    final next = toggleOption(group, _selected, optionId);
    if (next == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('${group.name}: maksimal ${group.maxSelect} pilihan.')));
      return;
    }
    setState(() => _selected = next);
  }

  void _add(ProductConfiguration product) {
    final CartLine line;
    try {
      line = product.buildLine(selectedModifierIds: _selected, qty: _qty, note: _note.text);
    } on ModifierSelectionException catch (error) {
      showAppSnack(context, error.issues.first.message, isError: true);
      return;
    } catch (_) {
      showAppSnack(context, 'Produk tidak dapat ditambahkan.', isError: true);
      return;
    }
    ref.read(cartControllerProvider.notifier).addLine(line);
    showAppSnack(context, '${line.name} ditambahkan ke keranjang');
    Navigator.of(context).pop();
  }
}

class _GroupSection extends StatelessWidget {
  const _GroupSection({required this.group, required this.selected, required this.onTap});

  final ModifierGroupConfig group;
  final Set<String> selected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final count = group.options.where((option) => selected.contains(option.id)).length;
    final missing = count < group.minSelect;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(group.name, style: context.text.titleMedium)),
            StatusPill(
              label: group.isRequired ? 'Wajib' : 'Opsional',
              dense: true,
              foreground: group.isRequired ? context.statusColors.onWarningContainer : DevozPalette.inkSoft,
              background: group.isRequired ? context.statusColors.warningContainer : DevozPalette.neutralContainer,
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          missing ? '${group.ruleLabel} · belum lengkap' : group.ruleLabel,
          style: context.text.bodySmall?.copyWith(color: missing ? context.colors.error : DevozPalette.inkSoft),
        ),
        const SizedBox(height: 8),
        for (final option in group.options)
          _OptionRow(
            label: option.name,
            price: option.price,
            selected: selected.contains(option.id),
            multiple: !group.isSingleChoice,
            onTap: () => onTap(option.id),
          ),
      ],
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.price,
    required this.selected,
    required this.multiple,
    required this.onTap,
  });

  final String label;
  final int price;
  final bool selected;
  final bool multiple;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final IconData icon;
    if (multiple) {
      icon = selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded;
    } else {
      icon = selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded;
    }
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Row(
              children: [
                Icon(icon, color: selected ? DevozPalette.primary : DevozPalette.inkFaint),
                const SizedBox(width: 12),
                Expanded(child: Text(label, style: context.text.bodyLarge)),
                Text(
                  price == 0 ? 'Gratis' : '+ ${formatRupiah(price)}',
                  style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
