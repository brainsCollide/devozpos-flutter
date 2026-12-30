import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/app/data_providers.dart';
import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/sync/outbox_state.dart';
import 'package:devoz_pos/core/sync/sync_controller.dart';
import 'package:devoz_pos/core/sync/sync_models.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/utilities/dates.dart';
import 'package:devoz_pos/shared/utilities/labels.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/empty_state.dart';
import 'package:devoz_pos/shared/widgets/inline_notice.dart';
import 'package:devoz_pos/shared/widgets/section_card.dart';
import 'package:devoz_pos/shared/widgets/status_pill.dart';

class SyncScreen extends ConsumerWidget {
  const SyncScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(networkStatusProvider).value;
    final counts = ref.watch(outboxCountsProvider).value ?? const OutboxCounts();
    final operations = ref.watch(unsyncedOperationsProvider).value ?? const <OutboxOperationRow>[];
    final latest = ref.watch(latestSyncRunProvider).value;
    final runs = ref.watch(recentSyncRunsProvider).value ?? const <SyncRunRow>[];
    final syncState = ref.watch(syncControllerProvider);
    final subscription = ref.watch(subscriptionProvider).value;
    final now = ref.watch(clockProvider)();

    final compact = MediaQuery.sizeOf(context).width < 640;
    final padding = compact
        ? const EdgeInsets.fromLTRB(16, 14, 16, 32)
        : const EdgeInsets.fromLTRB(28, 24, 28, 36);

    return SingleChildScrollView(
      padding: padding,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sinkronisasi', style: context.text.headlineLarge),
              const SizedBox(height: 4),
              Text(
                'Antrean operasi tersimpan di SQLite perangkat dan dikirim berurutan ke server. Operasi hanya dihapus dari antrean setelah server mengonfirmasinya.',
                style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft, height: 1.55),
              ),
              const SizedBox(height: 18),
              if (online == false) ...[
                const InlineNotice(
                  title: 'Mode offline',
                  message:
                      'Perangkat tidak terhubung ke internet. Operasi baru tetap tersimpan aman dan dikirim otomatis saat koneksi kembali.',
                  icon: Icons.wifi_off_rounded,
                ),
                const SizedBox(height: 14),
              ],
              if (subscription != null && subscription.state == 'expired') ...[
                const InlineNotice(
                  title: 'Langganan berakhir',
                  message: 'Server menolak sinkronisasi sampai langganan diperpanjang. Antrean tetap tersimpan di perangkat.',
                  tone: NoticeTone.danger,
                  icon: Icons.event_busy_rounded,
                ),
                const SizedBox(height: 14),
              ],
              _StatusCard(
                online: online,
                latest: latest,
                syncState: syncState,
                now: now,
                onSyncNow: online == false
                    ? null
                    : () => ref.read(syncControllerProvider.notifier).syncNow(trigger: 'manual'),
              ),
              const SizedBox(height: 16),
              _CountGrid(counts: counts),
              const SizedBox(height: 16),
              _QueueCard(
                operations: operations,
                unsyncedCount: counts.unsynced,
                now: now,
                onRetry: (opId) => ref.read(syncControllerProvider.notifier).retryOperation(opId),
              ),
              const SizedBox(height: 16),
              _HistoryCard(runs: runs, now: now),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.online,
    required this.latest,
    required this.syncState,
    required this.now,
    required this.onSyncNow,
  });

  final bool? online;
  final SyncRunRow? latest;
  final SyncUiState syncState;
  final DateTime now;
  final VoidCallback? onSyncNow;

  @override
  Widget build(BuildContext context) {
    final status = context.statusColors;
    final isOffline = online == false;
    final run = latest;
    final outcome = syncState.lastOutcome;

    String lastLine;
    if (run == null) {
      lastLine = 'Belum ada sinkronisasi di perangkat ini.';
    } else if (run.outcome == 'running') {
      lastLine = 'Sinkronisasi sedang berjalan…';
    } else if (run.finishedAt != null) {
      lastLine = 'Terakhir ${formatDateTime(run.finishedAt!)} · ${formatRelative(run.finishedAt!, now)} · ${syncOutcomeLabel(run.outcome)}';
    } else {
      lastLine = 'Sinkronisasi terakhir belum selesai.';
    }

    final showNotice = syncState.lastMessage != null &&
        syncState.lastMessage!.isNotEmpty &&
        outcome != null &&
        outcome != SyncRunOutcome.success;

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isOffline ? DevozPalette.neutralContainer : status.successContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  isOffline ? Icons.cloud_off_rounded : Icons.cloud_done_rounded,
                  size: 24,
                  color: isOffline ? DevozPalette.inkSoft : status.onSuccessContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isOffline ? 'Perangkat offline' : 'Siap sinkronisasi',
                            style: context.text.titleLarge,
                          ),
                        ),
                        StatusPill(
                          label: isOffline ? 'Offline' : 'Online',
                          icon: isOffline ? Icons.wifi_off_rounded : Icons.wifi_rounded,
                          foreground: isOffline ? DevozPalette.inkSoft : status.success,
                          background: isOffline ? DevozPalette.neutralContainer : status.successContainer,
                          dense: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      lastLine,
                      style: context.text.bodySmall?.copyWith(color: DevozPalette.inkSoft, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          AppButton(
            label: syncState.syncing ? 'Menyinkronkan…' : 'Sinkronkan sekarang',
            icon: Icons.sync_rounded,
            loading: syncState.syncing,
            onPressed: onSyncNow,
          ),
          if (showNotice) ...[
            const SizedBox(height: 12),
            InlineNotice(
              message: syncState.lastMessage!,
              tone: switch (outcome) {
                SyncRunOutcome.networkError || SyncRunOutcome.skippedOffline => NoticeTone.warning,
                SyncRunOutcome.subscriptionExpired ||
                SyncRunOutcome.failed ||
                SyncRunOutcome.partial ||
                SyncRunOutcome.sessionExpired =>
                  NoticeTone.danger,
                _ => NoticeTone.neutral,
              },
              icon: outcome == SyncRunOutcome.networkError || outcome == SyncRunOutcome.skippedOffline
                  ? Icons.wifi_off_rounded
                  : outcome == SyncRunOutcome.partial
                      ? Icons.info_outline_rounded
                      : Icons.error_outline_rounded,
            ),
          ],
          if (isOffline) ...[
            const SizedBox(height: 12),
            Text(
              'Tombol sinkronisasi aktif kembali otomatis saat perangkat tersambung.',
              style: context.text.bodySmall?.copyWith(fontSize: 12.5, color: DevozPalette.inkFaint),
            ),
          ],
        ],
      ),
    );
  }
}

class _CountGrid extends StatelessWidget {
  const _CountGrid({required this.counts});

  final OutboxCounts counts;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      _CountTile(label: 'Menunggu', count: counts.pending, icon: Icons.hourglass_top_rounded, tone: _CountTone.neutral),
      _CountTile(label: 'Dikirim', count: counts.syncing, icon: Icons.cloud_upload_outlined, tone: _CountTone.info),
      _CountTile(label: 'Terkirim', count: counts.synced, icon: Icons.check_circle_outline_rounded, tone: _CountTone.success),
      _CountTile(label: 'Gagal', count: counts.failed, icon: Icons.error_outline_rounded, tone: _CountTone.danger),
      _CountTile(
        label: 'Perlu ditinjau',
        count: counts.requiresReview,
        icon: Icons.flag_outlined,
        tone: _CountTone.warning,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 12.0;
        const minWidth = 150.0;
        final width = constraints.maxWidth;
        final columns = ((width + spacing) / (minWidth + spacing)).floor().clamp(1, tiles.length);
        final tileWidth = (width - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final tile in tiles) SizedBox(width: tileWidth, child: tile),
          ],
        );
      },
    );
  }
}

enum _CountTone { neutral, info, success, warning, danger }

class _CountTile extends StatelessWidget {
  const _CountTile({required this.label, required this.count, required this.icon, required this.tone});

  final String label;
  final int count;
  final IconData icon;
  final _CountTone tone;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final status = context.statusColors;
    final (Color background, Color foreground) = switch (tone) {
      _CountTone.neutral => (DevozPalette.neutralContainer, DevozPalette.inkSoft),
      _CountTone.info => (scheme.primaryContainer, scheme.onPrimaryContainer),
      _CountTone.success => (status.successContainer, status.onSuccessContainer),
      _CountTone.warning => (status.warningContainer, status.onWarningContainer),
      _CountTone.danger => (scheme.errorContainer, scheme.onErrorContainer),
    };
    final emphasize = count > 0 && tone != _CountTone.success && tone != _CountTone.neutral;

    return SectionCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 17, color: foreground),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelMedium?.copyWith(color: DevozPalette.inkSoft, fontSize: 12.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '$count',
            style: context.text.headlineLarge?.copyWith(
              fontSize: 26,
              fontFeatures: DevozTheme.tabular,
              color: emphasize
                  ? switch (tone) {
                      _CountTone.danger => scheme.error,
                      _CountTone.warning => status.onWarningContainer,
                      _ => DevozPalette.ink,
                    }
                  : (count == 0 ? DevozPalette.inkFaint : DevozPalette.ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueCard extends StatelessWidget {
  const _QueueCard({
    required this.operations,
    required this.unsyncedCount,
    required this.now,
    required this.onRetry,
  });

  final List<OutboxOperationRow> operations;
  final int unsyncedCount;
  final DateTime now;
  final ValueChanged<String> onRetry;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Row(
              children: [
                Expanded(child: Text('Antrean operasi', style: context.text.titleLarge)),
                StatusPill(
                  label: unsyncedCount == 0 ? 'Kosong' : '$unsyncedCount belum terkirim',
                  foreground: unsyncedCount == 0 ? context.statusColors.success : context.statusColors.onWarningContainer,
                  background: unsyncedCount == 0
                      ? context.statusColors.successContainer
                      : context.statusColors.warningContainer,
                  dense: true,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (operations.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: EmptyState(
                icon: Icons.cloud_done_outlined,
                title: 'Semua operasi terkirim',
                message: 'Tidak ada antrean. Operasi dari transaksi baru akan muncul di sini sampai server mengonfirmasinya.',
              ),
            )
          else
            for (var i = 0; i < operations.length; i++) ...[
              _OperationRow(operation: operations[i], now: now, onRetry: onRetry),
              if (i < operations.length - 1) const Divider(height: 1),
            ],
        ],
      ),
    );
  }
}

class _OperationRow extends StatelessWidget {
  const _OperationRow({required this.operation, required this.now, required this.onRetry});

  final OutboxOperationRow operation;
  final DateTime now;
  final ValueChanged<String> onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final status = context.statusColors;
    final state = OutboxState.parse(operation.state);

    final (Color foreground, Color background) = switch (state) {
      OutboxState.pending => (status.onNeutralContainer, status.neutralContainer),
      OutboxState.syncing => (scheme.onPrimaryContainer, scheme.primaryContainer),
      OutboxState.synced => (status.onSuccessContainer, status.successContainer),
      OutboxState.failed => (scheme.onErrorContainer, scheme.errorContainer),
      OutboxState.requiresReview => (status.onWarningContainer, status.warningContainer),
    };

    final shortId = operation.opId.length > 8 ? operation.opId.substring(0, 8) : operation.opId;
    final error = operation.lastError;
    final nextAttempt = operation.nextAttemptAt;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: DevozPalette.neutralContainer, borderRadius: BorderRadius.circular(12)),
            child: Icon(_operationIcon(operation.type), size: 20, color: DevozPalette.inkSoft),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(outboxTypeLabel(operation.type), style: context.text.titleMedium),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(label: outboxStateLabel(state), foreground: foreground, background: background, dense: true),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  operation.attempts > 0
                      ? 'ID $shortId · ${formatDateTime(operation.createdAt)} · ${operation.attempts}× dicoba'
                      : 'ID $shortId · ${formatDateTime(operation.createdAt)}',
                  style: context.text.bodySmall?.copyWith(fontSize: 12.5, color: DevozPalette.inkSoft),
                ),
                if (error != null && error.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    error,
                    style: context.text.bodySmall?.copyWith(
                      fontSize: 13,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                      color: state.needsAttention ? scheme.error : DevozPalette.inkSoft,
                    ),
                  ),
                ],
                if (state == OutboxState.pending && nextAttempt != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    nextAttempt.isAfter(now)
                        ? 'Dicoba ulang otomatis sekitar ${formatTime(nextAttempt)}'
                        : 'Menunggu giliran kirim',
                    style: context.text.bodySmall?.copyWith(fontSize: 12.5, color: DevozPalette.inkSoft),
                  ),
                ],
                if (state == OutboxState.failed) ...[
                  const SizedBox(height: 10),
                  AppButton(
                    label: 'Coba lagi',
                    icon: Icons.refresh_rounded,
                    variant: AppButtonVariant.secondary,
                    compact: true,
                    expand: false,
                    onPressed: () => onRetry(operation.opId),
                  ),
                ],
                if (state == OutboxState.requiresReview) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Tidak dikirim ulang otomatis karena ditolak permanen oleh server. Selesaikan bersama owner di dashboard, lalu buat transaksi baru bila diperlukan.',
                    style: context.text.bodySmall?.copyWith(fontSize: 12.5, color: DevozPalette.inkSoft, height: 1.45),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.runs, required this.now});

  final List<SyncRunRow> runs;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Text('Riwayat sinkronisasi', style: context.text.titleLarge),
          ),
          const Divider(height: 1),
          if (runs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: EmptyState(
                icon: Icons.history_toggle_off_rounded,
                title: 'Belum ada riwayat',
                message: 'Setiap upaya sinkronisasi, baik manual maupun otomatis, tercatat di sini.',
              ),
            )
          else
            for (var i = 0; i < runs.length; i++) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _outcomeBackground(context, runs[i].outcome),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(_outcomeIcon(runs[i].outcome), size: 18, color: _outcomeForeground(context, runs[i].outcome)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatDateTime(runs[i].startedAt),
                            style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${syncTriggerLabel(runs[i].triggerType)} · ${_runCounts(runs[i])}',
                            style: context.text.bodySmall?.copyWith(fontSize: 13, color: DevozPalette.inkSoft, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: syncOutcomeLabel(runs[i].outcome),
                      foreground: _outcomeForeground(context, runs[i].outcome),
                      background: _outcomeBackground(context, runs[i].outcome),
                      dense: true,
                    ),
                  ],
                ),
              ),
              if (i < runs.length - 1) const Divider(height: 1),
            ],
          if (runs.isNotEmpty) const SizedBox(height: 4),
        ],
      ),
    );
  }

  String _runCounts(SyncRunRow run) {
    final parts = <String>[];
    if (run.pulledCatalog) parts.add(run.catalogChanged ? 'katalog diperbarui' : 'katalog tetap');
    if (run.appliedCount > 0) parts.add('${run.appliedCount} diterapkan');
    if (run.duplicateCount > 0) parts.add('${run.duplicateCount} duplikat');
    if (run.failedCount > 0) parts.add('${run.failedCount} gagal');
    if (parts.isEmpty) return run.outcome == 'running' ? 'sedang berjalan' : 'tidak ada perubahan';
    return parts.join(' · ');
  }
}

IconData _operationIcon(String type) => switch (type) {
      'shift.open' || 'shift.close' => Icons.schedule_rounded,
      'cash.in' || 'cash.out' => Icons.account_balance_wallet_outlined,
      'order.create' => Icons.receipt_long_rounded,
      'order.add_items' => Icons.playlist_add_rounded,
      'payment.add' => Icons.payments_outlined,
      'item.void' => Icons.remove_circle_outline_rounded,
      'order.refund' => Icons.assignment_return_outlined,
      _ => Icons.sync_alt_rounded,
    };

Color _outcomeForeground(BuildContext context, String outcome) {
  final scheme = context.colors;
  final status = context.statusColors;
  return switch (outcome) {
    'success' => status.success,
    'partial' => status.warning,
    'running' => scheme.primary,
    'networkError' || 'sessionExpired' || 'subscriptionExpired' || 'failed' => scheme.error,
    _ => status.onNeutralContainer,
  };
}

Color _outcomeBackground(BuildContext context, String outcome) {
  final scheme = context.colors;
  final status = context.statusColors;
  return switch (outcome) {
    'success' => status.successContainer,
    'partial' => status.warningContainer,
    'running' => scheme.primaryContainer,
    'networkError' || 'sessionExpired' || 'subscriptionExpired' || 'failed' => scheme.errorContainer,
    _ => status.neutralContainer,
  };
}

IconData _outcomeIcon(String outcome) => switch (outcome) {
      'success' => Icons.check_rounded,
      'partial' => Icons.priority_high_rounded,
      'running' => Icons.autorenew_rounded,
      'networkError' => Icons.wifi_off_rounded,
      'sessionExpired' => Icons.lock_clock_outlined,
      'subscriptionExpired' => Icons.event_busy_rounded,
      _ => Icons.error_outline_rounded,
    };
