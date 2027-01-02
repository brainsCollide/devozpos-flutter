import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devoz_pos/app/router.dart';
import 'package:devoz_pos/core/database/order_repository.dart';
import 'package:devoz_pos/core/sync/sync_controller.dart';
import 'package:devoz_pos/features/cart/domain/order_totals.dart';
import 'package:devoz_pos/features/catalog/application/catalog_providers.dart';
import 'package:devoz_pos/features/orders/application/orders_providers.dart';
import 'package:devoz_pos/features/orders/domain/order_models.dart';
import 'package:devoz_pos/features/orders/domain/receipt_number.dart';
import 'package:devoz_pos/features/orders/presentation/order_pills.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/utilities/dates.dart';
import 'package:devoz_pos/shared/utilities/money.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/empty_state.dart';
import 'package:devoz_pos/shared/widgets/inline_notice.dart';
import 'package:devoz_pos/shared/widgets/section_card.dart';

/// Stored order with the item and price snapshots taken when it was saved.
/// What is shown here never changes when the catalog changes later.
class OrderDetailScreen extends ConsumerWidget {
  const OrderDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(orderDetailProvider(orderId));
    final tables = ref.watch(activeTablesProvider).value ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('Detail pesanan')),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => const Center(
          child: EmptyState(
            icon: Icons.error_outline_rounded,
            title: 'Pesanan tidak dapat dibaca',
            message: 'Terjadi kesalahan saat membaca data di perangkat.',
          ),
        ),
        data: (value) {
          if (value == null) {
            return Center(
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Pesanan tidak ditemukan',
                message: 'Pesanan ini tidak ada di perangkat.',
                action: AppButton(
                  label: 'Ke daftar pesanan',
                  expand: false,
                  variant: AppButtonVariant.secondary,
                  onPressed: () => context.go(AppRoutes.orders),
                ),
              ),
            );
          }
          final order = value.order;
          final type = OrderType.tryParse(order.orderType);
          final totals = OrderTotals.compute(
            subtotal: order.subtotal,
            discount: order.discount,
            serviceBp: order.serviceBp,
            taxBp: order.taxBp,
            taxInclusive: order.taxInclusive,
            roundTo: order.roundTo,
          );
          String? tableName;
          for (final table in tables) {
            if (table.id == order.tableId) tableName = table.name;
          }

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: [
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                ReceiptNumber.shortLabel(order.receiptNo),
                                style: context.text.headlineSmall?.copyWith(color: DevozPalette.ink),
                              ),
                            ),
                            OrderSyncPill(status: value.syncStatus, dense: false),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'No. struk ${order.receiptNo}',
                          style: context.text.bodySmall?.copyWith(color: DevozPalette.inkFaint),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${formatDateTime(order.createdAt)} · ${type?.label ?? order.orderType}'
                          '${tableName != null ? ' · $tableName' : ''} · ${orderStatusLabel(order.status)}',
                          style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _SyncNotice(detail: value),
                  for (final line in value.lines) ...[
                    SectionCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  '${line.item.qty} × ${line.item.name}',
                                  style: context.text.titleMedium?.copyWith(color: DevozPalette.ink),
                                ),
                              ),
                              Text(formatRupiah(line.lineTotal), style: context.text.titleMedium),
                            ],
                          ),
                          Text(
                            formatRupiah(line.item.basePrice),
                            style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft),
                          ),
                          for (final modifier in line.modifiers)
                            Text(
                              '+ ${modifier.name}${modifier.price == 0 ? '' : ' (${formatRupiah(modifier.price)})'}',
                              style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft),
                            ),
                          if (line.item.note.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Catatan: ${line.item.note}',
                                style: context.text.bodyMedium?.copyWith(fontStyle: FontStyle.italic),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  const SizedBox(height: 2),
                  SectionCard(
                    child: Column(
                      children: [
                        _Row('Subtotal', formatRupiah(totals.subtotal)),
                        if (order.serviceBp > 0)
                          _Row('Layanan ${formatBasisPointsAsPercent(order.serviceBp)}', formatRupiah(totals.service)),
                        if (order.taxBp > 0)
                          _Row(
                            'Pajak ${formatBasisPointsAsPercent(order.taxBp)}${order.taxInclusive ? ' (sudah termasuk)' : ''}',
                            formatRupiah(totals.tax),
                          ),
                        if (totals.roundingAdjustment != 0) _Row('Pembulatan', formatRupiah(totals.roundingAdjustment)),
                        const Divider(height: 24),
                        _Row('Total', formatRupiah(order.total), strong: true),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const InlineNotice(
                    message: 'Pembayaran belum tersedia di versi ini. Pesanan tetap berstatus terbuka.',
                    icon: Icons.payments_outlined,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SyncNotice extends ConsumerWidget {
  const _SyncNotice({required this.detail});

  final OrderDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = detail.syncError;
    final syncing = ref.watch(syncControllerProvider).syncing;

    Widget? retryButton() => AppButton(
          label: 'Coba kirim sekarang',
          icon: Icons.sync_rounded,
          expand: false,
          compact: true,
          variant: AppButtonVariant.secondary,
          loading: syncing,
          onPressed: () async {
            final summary = await ref.read(syncControllerProvider.notifier).syncNow(trigger: 'manual');
            if (!context.mounted) return;
            if (summary == null) {
              showAppSnack(context, 'Tidak dapat menyinkron sekarang. Periksa koneksi internet.', isError: true);
            }
          },
        );

    final (String, NoticeTone, IconData, Widget?)? content = switch (detail.syncStatus) {
      OrderSyncStatus.pending when error != null => (
          'Percobaan kirim terakhir gagal: $error. Akan dicoba lagi otomatis.',
          NoticeTone.warning,
          Icons.cloud_upload_rounded,
          retryButton(),
        ),
      OrderSyncStatus.pending || OrderSyncStatus.syncing => (
          'Tersimpan aman di perangkat. Akan dikirim ke server otomatis saat tersambung.',
          NoticeTone.info,
          Icons.cloud_upload_rounded,
          detail.syncStatus == OrderSyncStatus.pending ? retryButton() : null,
        ),
      OrderSyncStatus.synced => ('Order sudah diterima server.', NoticeTone.success, Icons.cloud_done_rounded, null),
      OrderSyncStatus.failed || OrderSyncStatus.requiresReview => (
          '${error ?? 'Server menolak atau gagal memproses order ini.'} Buka tab Sinkron untuk detail atau coba lagi.',
          NoticeTone.danger,
          Icons.report_problem_rounded,
          null,
        ),
      OrderSyncStatus.notQueued => null,
    };
    if (content == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InlineNotice(message: content.$1, tone: content.$2, icon: content.$3, action: content.$4),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.strong = false});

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
