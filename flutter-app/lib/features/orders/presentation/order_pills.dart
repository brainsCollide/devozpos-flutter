import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/features/orders/domain/order_models.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/widgets/status_pill.dart';

/// Badge for the sync state of one local order.
class OrderSyncPill extends StatelessWidget {
  const OrderSyncPill({super.key, required this.status, this.dense = true});

  final OrderSyncStatus status;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final colors = context.statusColors;
    final scheme = context.colors;
    final (Color foreground, Color background, IconData icon) = switch (status) {
      OrderSyncStatus.synced => (colors.onSuccessContainer, colors.successContainer, Icons.cloud_done_rounded),
      OrderSyncStatus.syncing => (scheme.onPrimaryContainer, scheme.primaryContainer, Icons.cloud_sync_rounded),
      OrderSyncStatus.failed => (scheme.onErrorContainer, scheme.errorContainer, Icons.cloud_off_rounded),
      OrderSyncStatus.requiresReview => (scheme.onErrorContainer, scheme.errorContainer, Icons.report_problem_rounded),
      OrderSyncStatus.pending => (colors.onWarningContainer, colors.warningContainer, Icons.cloud_upload_rounded),
      OrderSyncStatus.notQueued => (colors.onNeutralContainer, colors.neutralContainer, Icons.help_outline_rounded),
    };
    return StatusPill(label: status.label, foreground: foreground, background: background, icon: icon, dense: dense);
  }
}
