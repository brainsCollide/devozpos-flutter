import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devoz_pos/app/router.dart';
import 'package:devoz_pos/core/database/order_repository.dart';
import 'package:devoz_pos/features/orders/application/orders_providers.dart';
import 'package:devoz_pos/features/orders/domain/order_models.dart';
import 'package:devoz_pos/features/orders/domain/receipt_number.dart';
import 'package:devoz_pos/features/orders/presentation/order_pills.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/utilities/dates.dart';
import 'package:devoz_pos/shared/utilities/money.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/empty_state.dart';
import 'package:devoz_pos/shared/widgets/section_card.dart';
import 'package:devoz_pos/shared/widgets/status_pill.dart';

/// Orders stored on this device, newest first, with their sync state.
class OrdersScreen extends ConsumerWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(ordersProvider);
    final compact = MediaQuery.sizeOf(context).width < 620;
    final horizontal = compact ? 16.0 : 28.0;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(horizontal, compact ? 14 : 24, horizontal, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pesanan', style: context.text.headlineLarge),
                  const SizedBox(height: 4),
                  Text(
                    'Order yang dibuat di perangkat ini. Tersimpan lokal dan dikirim otomatis saat tersambung.',
                    style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft),
                  ),
                ],
              ),
            ),
            Expanded(
              child: orders.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stackTrace) => const Center(
                  child: EmptyState(
                    icon: Icons.error_outline_rounded,
                    title: 'Pesanan tidak dapat dibaca',
                    message: 'Terjadi kesalahan saat membaca data di perangkat.',
                  ),
                ),
                data: (entries) {
                  if (entries.isEmpty) {
                    return Center(
                      child: EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'Belum ada pesanan',
                        message: 'Pesanan yang Anda simpan akan muncul di sini.',
                        action: AppButton(
                          label: 'Buka menu',
                          expand: false,
                          variant: AppButtonVariant.secondary,
                          onPressed: () => context.go(AppRoutes.menu),
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 24),
                    itemCount: entries.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => _OrderTile(entry: entries[index]),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({required this.entry});

  final OrderListEntry entry;

  @override
  Widget build(BuildContext context) {
    final order = entry.order;
    final type = OrderType.tryParse(order.orderType);
    return SectionCard(
      padding: const EdgeInsets.all(16),
      onTap: () => context.push(AppRoutes.orderDetail(order.id)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      ReceiptNumber.shortLabel(order.receiptNo),
                      style: context.text.titleMedium?.copyWith(color: DevozPalette.ink),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: orderStatusLabel(order.status),
                      dense: true,
                      foreground: DevozPalette.inkSoft,
                      background: DevozPalette.neutralContainer,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${formatDateTime(order.createdAt)} · ${type?.label ?? order.orderType} · ${entry.itemCount} item',
                  style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft),
                ),
                const SizedBox(height: 8),
                OrderSyncPill(status: entry.syncStatus),
              ],
            ),
          ),
          Text(formatRupiah(order.total), style: context.text.titleMedium?.copyWith(color: DevozPalette.ink)),
          const Icon(Icons.chevron_right_rounded, color: DevozPalette.inkFaint),
        ],
      ),
    );
  }
}
