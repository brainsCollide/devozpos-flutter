import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devoz_pos/app/data_providers.dart';
import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/app/router.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/cashier_repository.dart';
import 'package:devoz_pos/core/database/catalog_repository.dart';
import 'package:devoz_pos/core/database/local_summary_repository.dart';
import 'package:devoz_pos/core/sync/outbox_state.dart';
import 'package:devoz_pos/core/sync/sync_controller.dart';
import 'package:devoz_pos/core/sync/sync_models.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';
import 'package:devoz_pos/features/dashboard/presentation/widgets/dashboard_stat_tile.dart';
import 'package:devoz_pos/features/dashboard/presentation/widgets/shift_hero_card.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/utilities/dates.dart';
import 'package:devoz_pos/shared/utilities/labels.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/empty_state.dart';
import 'package:devoz_pos/shared/widgets/inline_notice.dart';
import 'package:devoz_pos/shared/widgets/section_card.dart';
import 'package:devoz_pos/shared/widgets/status_pill.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider).value;
    if (auth is! AuthDeviceBound) return const SizedBox.shrink();
    final session = auth.session;

    final online = ref.watch(networkStatusProvider).value;
    final summary = ref.watch(todaySummaryProvider).value ?? LocalDaySummary.empty;
    final counts = ref.watch(outboxCountsProvider).value ?? const OutboxCounts();
    final cashier = ref.watch(currentCashierProvider).value;
    final outlet = ref.watch(outletProvider).value;
    final subscription = ref.watch(subscriptionProvider).value;
    final catalog = ref.watch(catalogOverviewProvider).value;
    final openShift = ref.watch(openShiftProvider).value;
    final lastRun = ref.watch(latestSyncRunProvider).value;
    final syncState = ref.watch(syncControllerProvider);
    final now = ref.watch(clockProvider)();

    final subscriptionNotice = _subscriptionNotice(subscription);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 980;
        final compact = constraints.maxWidth < 620;
        final padding = compact
            ? const EdgeInsets.fromLTRB(16, 14, 16, 32)
            : const EdgeInsets.fromLTRB(28, 24, 28, 36);

        final statTiles = [
          DashboardStatTile(
            icon: Icons.receipt_long_rounded,
            label: 'Transaksi hari ini',
            value: '${summary.transactionCount}',
            caption: 'Order lunas · lokal di perangkat',
            onTap: null,
          ),
          DashboardStatTile(
            icon: Icons.cloud_upload_rounded,
            label: 'Menunggu sinkron',
            value: '${counts.unsynced}',
            caption: counts.unsynced == 0
                ? 'Semua operasi sudah terkirim'
                : counts.requiresReview > 0 || counts.failed > 0
                    ? '${counts.failed} gagal · ${counts.requiresReview} perlu ditinjau'
                    : 'Akan dikirim otomatis saat tersambung',
            tone: counts.requiresReview > 0 || counts.failed > 0
                ? StatTone.danger
                : counts.unsynced > 0
                    ? StatTone.warning
                    : StatTone.success,
            onTap: () => context.go(AppRoutes.sync),
          ),
          DashboardStatTile(
            icon: Icons.storefront_rounded,
            label: 'Katalog produk',
            value: '${catalog?.activeProducts ?? 0}',
            caption: catalog?.syncedAt == null
                ? 'Belum pernah sinkron'
                : 'Sinkron ${formatRelative(catalog!.syncedAt!, now)} · versi ${catalog.shortVersion}',
            tone: catalog?.hasCatalog == true ? StatTone.info : StatTone.neutral,
          ),
        ];

        final cashierCard = _KasirCard(
          cashier: cashier,
          onChoose: () => _chooseCashier(context, ref),
        );

        final deviceCard = _DeviceCard(session: session, outlet: outlet, now: now);

        final syncCard = _SyncCard(
          online: online,
          lastRun: lastRun,
          catalog: catalog,
          counts: counts,
          syncState: syncState,
          now: now,
          onSyncNow: online == false
              ? null
              : () => ref.read(syncControllerProvider.notifier).syncNow(trigger: 'manual'),
          onOpenSync: () => context.go(AppRoutes.sync),
        );

        return SingleChildScrollView(
          padding: padding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Ringkasan', style: context.text.headlineLarge),
                  const SizedBox(height: 4),
                  Text(
                    '${formatFullDate(now)} · ${outlet?.name ?? session.outletName}',
                    style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft),
                  ),
                  const SizedBox(height: 18),
                  if (online == false) ...[
                    const InlineNotice(
                      title: 'Mode offline',
                      message:
                          'Transaksi tetap tersimpan di perangkat dan dikirim otomatis saat internet tersambung. Angka di halaman ini berasal dari data lokal.',
                      icon: Icons.wifi_off_rounded,
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (subscriptionNotice != null) ...[
                    subscriptionNotice,
                    const SizedBox(height: 14),
                  ],
                  ShiftHeroCard(summary: summary, openShift: openShift),
                  const SizedBox(height: 16),
                  _TileGrid(minTileWidth: 250, children: statTiles),
                  const SizedBox(height: 16),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: Column(
                            children: [
                              cashierCard,
                              const SizedBox(height: 16),
                              deviceCard,
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(flex: 5, child: syncCard),
                      ],
                    )
                  else ...[
                    cashierCard,
                    const SizedBox(height: 16),
                    deviceCard,
                    const SizedBox(height: 16),
                    syncCard,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _chooseCashier(BuildContext context, WidgetRef ref) async {
    final result = await context.push<bool>(AppRoutes.cashier);
    if (result == true && context.mounted) {
      showAppSnack(context, 'Kasir aktif diperbarui.');
    }
  }

  Widget? _subscriptionNotice(CachedSubscription? subscription) {
    if (subscription == null) return null;
    if (subscription.state == 'expired') {
      return InlineNotice(
        title: 'Langganan berakhir',
        message:
            'Transaksi tetap tersimpan di perangkat, tetapi server menolak sinkronisasi sampai pemilik memperpanjang langganan.',
        tone: NoticeTone.danger,
        icon: Icons.event_busy_rounded,
      );
    }
    if (subscription.state == 'grace') {
      return InlineNotice(
        title: 'Masa tenggang langganan',
        message:
            'Masa tenggang berakhir ${formatShortDate(subscription.graceUntil)}. Sinkronisasi masih berjalan selama masa tenggang.',
        tone: NoticeTone.warning,
        icon: Icons.hourglass_bottom_rounded,
      );
    }
    return null;
  }
}

class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.children, required this.minTileWidth});

  static const double spacing = 16;

  final List<Widget> children;
  final double minTileWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = ((width + spacing) / (minTileWidth + spacing)).floor().clamp(1, children.length);
        final tileWidth = (width - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children) SizedBox(width: tileWidth, child: child),
          ],
        );
      },
    );
  }
}

class _KasirCard extends StatelessWidget {
  const _KasirCard({required this.cashier, required this.onChoose});

  final CashierInfo? cashier;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final active = cashier;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: DevozPalette.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.person_rounded, size: 24, color: context.colors.onPrimaryContainer),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Kasir aktif', style: context.text.labelMedium),
                    const SizedBox(height: 3),
                    Text(
                      active?.name ?? 'Belum dipilih',
                      style: context.text.titleLarge?.copyWith(
                        color: active == null ? DevozPalette.inkSoft : DevozPalette.ink,
                      ),
                    ),
                    if (active != null) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          StatusPill(
                            label: employeeRoleLabel(active.role),
                            foreground: context.colors.onPrimaryContainer,
                            background: DevozPalette.primaryContainer,
                            dense: true,
                          ),
                          Text(
                            'bertugas sejak ${formatTime(active.selectedAt)}',
                            style: context.text.bodySmall?.copyWith(fontSize: 13, color: DevozPalette.inkSoft),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AppButton(
            label: active == null ? 'Pilih kasir' : 'Ganti kasir',
            icon: Icons.dialpad_rounded,
            variant: active == null ? AppButtonVariant.primary : AppButtonVariant.secondary,
            compact: true,
            onPressed: onChoose,
          ),
          const SizedBox(height: 12),
          Text(
            'PIN diverifikasi langsung di perangkat ini dan tidak pernah disimpan.',
            style: context.text.bodySmall?.copyWith(fontSize: 13, color: DevozPalette.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({required this.session, required this.outlet, required this.now});

  final DeviceSession session;
  final CachedOutlet? outlet;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final expiringSoon = session.expiresSoonAt(now);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Perangkat', style: context.text.titleLarge)),
              if (expiringSoon)
                StatusPill(
                  label: 'Segera berakhir',
                  foreground: context.statusColors.onWarningContainer,
                  background: context.statusColors.warningContainer,
                  icon: Icons.warning_amber_rounded,
                  dense: true,
                ),
            ],
          ),
          const SizedBox(height: 6),
          _InfoRow(
            icon: Icons.storefront_outlined,
            label: 'Outlet',
            value: outlet?.name ?? session.outletName,
          ),
          _InfoRow(
            icon: Icons.tablet_android_rounded,
            label: 'Nama perangkat',
            value: session.deviceName,
          ),
          _InfoRow(
            icon: Icons.fingerprint_rounded,
            label: 'ID perangkat',
            value: session.shortDeviceId,
          ),
          _InfoRow(
            icon: Icons.verified_user_outlined,
            label: 'Token berlaku sampai',
            value: formatShortDate(session.expiresAt),
            showDivider: false,
          ),
        ],
      ),
    );
  }
}

class _SyncCard extends StatelessWidget {
  const _SyncCard({
    required this.online,
    required this.lastRun,
    required this.catalog,
    required this.counts,
    required this.syncState,
    required this.now,
    required this.onSyncNow,
    required this.onOpenSync,
  });

  final bool? online;
  final SyncRunRow? lastRun;
  final CatalogOverview? catalog;
  final OutboxCounts counts;
  final SyncUiState syncState;
  final DateTime now;
  final VoidCallback? onSyncNow;
  final VoidCallback onOpenSync;

  @override
  Widget build(BuildContext context) {
    final run = lastRun;
    final runMessage = syncState.lastMessage;
    final outcome = syncState.lastOutcome;

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Sinkronisasi & katalog', style: context.text.titleLarge)),
              if (online != null)
                StatusPill(
                  label: online! ? 'Online' : 'Offline',
                  icon: online! ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                  foreground: online! ? context.statusColors.success : DevozPalette.inkSoft,
                  background: online! ? context.statusColors.successContainer : DevozPalette.neutralContainer,
                  dense: true,
                ),
            ],
          ),
          const SizedBox(height: 6),
          _InfoRow(
            icon: Icons.schedule_rounded,
            label: 'Terakhir sinkron',
            value: run?.finishedAt == null
                ? 'Belum pernah'
                : '${formatDateTime(run!.finishedAt!)} · ${formatRelative(run.finishedAt!, now)}',
          ),
          _InfoRow(
            icon: Icons.cloud_done_outlined,
            label: 'Hasil terakhir',
            value: _runSummary(run),
          ),
          _InfoRow(
            icon: Icons.inventory_2_outlined,
            label: 'Katalog',
            value: catalog != null && catalog!.hasCatalog
                ? '${catalog!.activeProducts} produk · ${catalog!.activeCategories} kategori · versi ${catalog!.shortVersion}'
                : 'Belum pernah diunduh',
            showDivider: false,
          ),
          if (runMessage != null && runMessage.isNotEmpty && outcome != null && outcome != SyncRunOutcome.success && outcome != SyncRunOutcome.skippedOffline) ...[
            const SizedBox(height: 12),
            InlineNotice(
              message: runMessage,
              tone: switch (outcome) {
                SyncRunOutcome.networkError => NoticeTone.warning,
                SyncRunOutcome.subscriptionExpired ||
                SyncRunOutcome.failed ||
                SyncRunOutcome.partial ||
                SyncRunOutcome.sessionExpired =>
                  NoticeTone.danger,
                _ => NoticeTone.neutral,
              },
              icon: outcome == SyncRunOutcome.networkError ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            label: syncState.syncing ? 'Menyinkronkan…' : 'Sinkronkan sekarang',
            icon: Icons.sync_rounded,
            loading: syncState.syncing,
            compact: true,
            onPressed: onSyncNow,
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              onPressed: onOpenSync,
              icon: const Icon(Icons.list_alt_rounded, size: 18),
              label: Text(counts.unsynced > 0 ? 'Lihat antrean (${counts.unsynced})' : 'Buka sinkronisasi'),
            ),
          ),
        ],
      ),
    );
  }

  String _runSummary(SyncRunRow? run) {
    if (run == null) return 'Belum ada riwayat';
    if (run.outcome == 'running') return 'Sedang berjalan…';
    final parts = <String>[];
    if (run.appliedCount > 0) parts.add('${run.appliedCount} diterapkan');
    if (run.duplicateCount > 0) parts.add('${run.duplicateCount} duplikat');
    if (run.failedCount > 0) parts.add('${run.failedCount} gagal');
    if (run.pulledCatalog) parts.add(run.catalogChanged ? 'katalog diperbarui' : 'katalog tetap');
    if (parts.isEmpty) parts.add(syncOutcomeLabel(run.outcome));
    return parts.join(' · ');
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.showDivider = true,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(icon, size: 18, color: DevozPalette.inkFaint),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 128,
                child: Text(label, style: context.text.labelMedium?.copyWith(color: DevozPalette.inkSoft)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value,
                  style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
        if (showDivider) const Divider(height: 1),
      ],
    );
  }
}
