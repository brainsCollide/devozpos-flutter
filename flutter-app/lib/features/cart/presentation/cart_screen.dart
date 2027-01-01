import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devoz_pos/app/data_providers.dart';
import 'package:devoz_pos/app/router.dart';
import 'package:devoz_pos/core/auth/employee_role.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/features/cart/application/cart_controller.dart';
import 'package:devoz_pos/features/cart/application/checkout_controller.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';
import 'package:devoz_pos/features/cart/domain/order_totals.dart';
import 'package:devoz_pos/features/catalog/application/catalog_providers.dart';
import 'package:devoz_pos/features/orders/domain/order_models.dart';
import 'package:devoz_pos/features/orders/domain/receipt_number.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/utilities/money.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/empty_state.dart';
import 'package:devoz_pos/shared/widgets/inline_notice.dart';
import 'package:devoz_pos/shared/widgets/section_card.dart';

/// Cart review and "save order". Saving writes the order and its sync
/// operation atomically to the local database; it never needs the network.
/// Payment is a later phase, so a saved order stays `open`.
class CartScreen extends ConsumerWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartControllerProvider);
    final checkout = ref.watch(checkoutControllerProvider);
    final outlet = ref.watch(outletProvider).value;
    final cashier = ref.watch(currentCashierProvider).value;
    final tables = ref.watch(activeTablesProvider).value ?? const <CachedTable>[];
    final canOrder = cashier != null && (EmployeeRole.tryParse(cashier.role)?.canTakeOrders ?? false);

    return Scaffold(
      appBar: AppBar(title: const Text('Keranjang')),
      body: cart.isEmpty
          ? Center(
              child: EmptyState(
                icon: Icons.shopping_bag_outlined,
                title: 'Keranjang kosong',
                message: 'Pilih produk dari menu untuk mulai membuat order.',
                action: AppButton(
                  label: 'Kembali ke menu',
                  expand: false,
                  variant: AppButtonVariant.secondary,
                  onPressed: () => context.go(AppRoutes.menu),
                ),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        children: [
                          if (cashier == null || !canOrder) ...[
                            InlineNotice(
                              tone: NoticeTone.warning,
                              icon: Icons.badge_outlined,
                              title: cashier == null ? 'Pilih kasir dulu' : 'Peran tidak dapat membuat order',
                              message: cashier == null
                                  ? 'Order dicatat atas nama karyawan yang sedang masuk.'
                                  : 'Masuk dengan karyawan lain yang boleh membuat order.',
                              action: AppButton(
                                label: 'Pilih karyawan',
                                expand: false,
                                compact: true,
                                variant: AppButtonVariant.secondary,
                                onPressed: () => context.push(AppRoutes.cashier),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (checkout.issues.isNotEmpty) ...[
                            _IssuesNotice(issues: checkout.issues),
                            const SizedBox(height: 12),
                          ],
                          if (checkout.errorMessage != null) ...[
                            InlineNotice(message: checkout.errorMessage!, tone: NoticeTone.danger, icon: Icons.error_outline_rounded),
                            const SizedBox(height: 12),
                          ],
                          for (final line in cart.lines) ...[
                            _CartLineCard(line: line),
                            const SizedBox(height: 10),
                          ],
                          const SizedBox(height: 6),
                          _OrderTypeCard(checkout: checkout, tables: tables),
                          const SizedBox(height: 12),
                          _TotalsCard(cart: cart, outlet: outlet),
                        ],
                      ),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  decoration: const BoxDecoration(
                    color: DevozPalette.surface,
                    border: Border(top: BorderSide(color: DevozPalette.outlineSoft)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: AppButton(
                          label: 'Simpan order',
                          icon: Icons.check_rounded,
                          loading: checkout.submitting,
                          onPressed: (!canOrder || outlet == null) ? null : () => _submit(context, ref),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> _submit(BuildContext context, WidgetRef ref) async {
    final placed = await ref.read(checkoutControllerProvider.notifier).submit();
    if (placed == null || !context.mounted) return;
    showAppSnack(context, 'Order ${ReceiptNumber.shortLabel(placed.order.receiptNo)} tersimpan di perangkat');
    context.go(AppRoutes.orderDetail(placed.order.id));
  }
}

class _IssuesNotice extends ConsumerWidget {
  const _IssuesNotice({required this.issues});

  final List<OrderIssue> issues;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drift = issues.any((issue) => issue.lineKey != null);
    return InlineNotice(
      tone: NoticeTone.danger,
      icon: Icons.error_outline_rounded,
      title: 'Order belum bisa disimpan',
      message: issues.map((issue) => '• ${issue.message}').join('\n'),
      action: drift
          ? AppButton(
              label: 'Perbarui keranjang',
              expand: false,
              compact: true,
              variant: AppButtonVariant.secondary,
              onPressed: () async {
                final messages = await ref.read(cartControllerProvider.notifier).refreshFromCatalog();
                ref.read(checkoutControllerProvider.notifier).clearMessages();
                if (!context.mounted) return;
                showAppSnack(context, messages.isEmpty ? 'Keranjang sudah sesuai katalog.' : messages.join('\n'));
              },
            )
          : null,
    );
  }
}

class _CartLineCard extends ConsumerWidget {
  const _CartLineCard({required this.line});

  final CartLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(cartControllerProvider.notifier);
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(line.name, style: context.text.titleMedium?.copyWith(color: DevozPalette.ink)),
              ),
              IconButton(
                tooltip: 'Hapus item',
                icon: const Icon(Icons.delete_outline_rounded, color: DevozPalette.inkSoft),
                onPressed: () => notifier.remove(line.key),
              ),
            ],
          ),
          Text(
            formatRupiah(line.basePrice),
            style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft),
          ),
          for (final modifier in line.modifiers)
            Text(
              '+ ${modifier.name}${modifier.price == 0 ? '' : ' (${formatRupiah(modifier.price)})'}',
              style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft),
            ),
          if (line.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Catatan: ${line.note}',
                style: context.text.bodyMedium?.copyWith(color: DevozPalette.ink, fontStyle: FontStyle.italic),
              ),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              IconButton.outlined(
                tooltip: 'Kurangi',
                onPressed: () => notifier.decrement(line.key),
                icon: const Icon(Icons.remove_rounded),
              ),
              SizedBox(width: 40, child: Text('${line.qty}', textAlign: TextAlign.center, style: context.text.titleMedium)),
              IconButton.outlined(
                tooltip: 'Tambah',
                onPressed: line.qty < maxLineQuantity ? () => notifier.increment(line.key) : null,
                icon: const Icon(Icons.add_rounded),
              ),
              IconButton(
                tooltip: 'Ubah catatan',
                icon: const Icon(Icons.edit_note_rounded, color: DevozPalette.inkSoft),
                onPressed: () async {
                  final result = await showDialog<String>(
                    context: context,
                    builder: (dialogContext) => _NoteDialog(initial: line.note),
                  );
                  if (result != null) notifier.setNote(line.key, result);
                },
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  formatRupiah(line.lineTotal),
                  style: context.text.titleMedium?.copyWith(color: DevozPalette.ink),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.initial});

  final String initial;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Catatan item'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: maxNoteLength,
        maxLines: 3,
        minLines: 1,
        decoration: const InputDecoration(hintText: 'Contoh: less sugar, tanpa es'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.of(context).pop(_controller.text), child: const Text('Simpan')),
      ],
    );
  }
}

class _OrderTypeCard extends ConsumerWidget {
  const _OrderTypeCard({required this.checkout, required this.tables});

  final CheckoutState checkout;
  final List<CachedTable> tables;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(checkoutControllerProvider.notifier);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Jenis order', style: context.text.titleMedium),
          const SizedBox(height: 10),
          SegmentedButton<OrderType>(
            showSelectedIcon: false,
            segments: [
              for (final type in OrderType.values) ButtonSegment<OrderType>(value: type, label: Text(type.label)),
            ],
            selected: {checkout.orderType},
            onSelectionChanged: (selection) => notifier.setOrderType(selection.first),
          ),
          if (checkout.orderType == OrderType.dineIn) ...[
            const SizedBox(height: 14),
            Text('Meja (opsional)', style: context.text.titleSmall),
            const SizedBox(height: 8),
            if (tables.isEmpty)
              Text(
                'Tidak ada meja di katalog. Order disimpan tanpa meja.',
                style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Tanpa meja'),
                    selected: checkout.tableId == null,
                    onSelected: (_) => notifier.setTable(null),
                  ),
                  for (final table in tables)
                    ChoiceChip(
                      label: Text(table.area.isEmpty ? table.name : '${table.area} · ${table.name}'),
                      selected: checkout.tableId == table.id,
                      onSelected: (_) => notifier.setTable(table.id),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.cart, required this.outlet});

  final Cart cart;
  final CachedOutlet? outlet;

  @override
  Widget build(BuildContext context) {
    final settings = outlet;
    if (settings == null) {
      return const InlineNotice(
        tone: NoticeTone.warning,
        message: 'Pengaturan outlet belum tersimpan. Sinkronkan sekali saat online sebelum menyimpan order.',
        icon: Icons.cloud_download_outlined,
      );
    }
    final totals = OrderTotals.compute(
      subtotal: cart.subtotal,
      serviceBp: settings.serviceBp,
      taxBp: settings.taxBp,
      taxInclusive: settings.taxInclusive,
      roundTo: settings.roundTo,
    );
    return SectionCard(
      child: Column(
        children: [
          _TotalRow(label: 'Subtotal (${cart.itemCount} item)', value: formatRupiah(totals.subtotal)),
          if (settings.serviceBp > 0)
            _TotalRow(label: 'Layanan ${formatBasisPointsAsPercent(settings.serviceBp)}', value: formatRupiah(totals.service)),
          if (settings.taxBp > 0)
            _TotalRow(
              label: 'Pajak ${formatBasisPointsAsPercent(settings.taxBp)}${settings.taxInclusive ? ' (sudah termasuk)' : ''}',
              value: formatRupiah(totals.tax),
            ),
          if (totals.roundingAdjustment != 0) _TotalRow(label: 'Pembulatan', value: formatRupiah(totals.roundingAdjustment)),
          const Divider(height: 24),
          _TotalRow(label: 'Total', value: formatRupiah(totals.total), strong: true),
          const SizedBox(height: 8),
          Text(
            'Total dihitung di perangkat dengan aturan yang sama seperti server; server tetap menghitung ulang saat sinkron.',
            style: context.text.bodySmall?.copyWith(color: DevozPalette.inkFaint),
          ),
        ],
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({required this.label, required this.value, this.strong = false});

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final style = strong
        ? context.text.titleLarge?.copyWith(color: DevozPalette.ink)
        : context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}
