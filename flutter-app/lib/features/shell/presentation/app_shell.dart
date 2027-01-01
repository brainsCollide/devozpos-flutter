import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devoz_pos/app/data_providers.dart';
import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/sync/outbox_state.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/widgets/devoz_mark.dart';
import 'package:devoz_pos/shared/widgets/status_pill.dart';

/// Responsive shell around the dashboard, menu, orders and sync monitor:
/// a sidebar on tablets, a compact header + bottom navigation on phones.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _goBranch(int index) {
    navigationShell.goBranch(index, initialLocation: index == navigationShell.currentIndex);
  }

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Keluar dari perangkat?'),
        content: const Text(
          'Token perangkat akan dihapus dari penyimpanan aman. Antrean operasi yang belum tersinkron tetap tersimpan di perangkat ini.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
              minimumSize: const Size(88, 44),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(authControllerProvider.notifier).signOut();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider).value;
    if (auth is! AuthDeviceBound) return const SizedBox.shrink();
    final session = auth.session;
    final outlet = ref.watch(outletProvider).value;
    final online = ref.watch(networkStatusProvider).value;
    final counts = ref.watch(outboxCountsProvider).value ?? const OutboxCounts();
    final wide = MediaQuery.sizeOf(context).width >= 880;

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            _Sidebar(
              session: session,
              outlet: outlet,
              online: online,
              counts: counts,
              currentIndex: navigationShell.currentIndex,
              onSelect: _goBranch,
              onSignOut: () => _confirmSignOut(context, ref),
            ),
            const VerticalDivider(width: 1, thickness: 1, color: DevozPalette.outlineSoft),
            Expanded(child: navigationShell),
          ],
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _MobileHeader(
              session: session,
              outlet: outlet,
              online: online,
              onSignOut: () => _confirmSignOut(context, ref),
            ),
            Expanded(child: navigationShell),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: DevozPalette.surface,
          border: Border(top: BorderSide(color: DevozPalette.outlineSoft)),
        ),
        child: NavigationBar(
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: _goBranch,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.space_dashboard_outlined),
              selectedIcon: Icon(Icons.space_dashboard_rounded),
              label: 'Ringkasan',
            ),
            const NavigationDestination(
              icon: Icon(Icons.storefront_outlined),
              selectedIcon: Icon(Icons.storefront_rounded),
              label: 'Menu',
            ),
            const NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long_rounded),
              label: 'Pesanan',
            ),
            NavigationDestination(
              icon: _QueueBadge(
                count: counts.unsynced,
                child: const Icon(Icons.sync_rounded),
              ),
              selectedIcon: _QueueBadge(
                count: counts.unsynced,
                child: const Icon(Icons.sync_rounded),
              ),
              label: 'Sinkron',
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueBadge extends StatelessWidget {
  const _QueueBadge({required this.count, required this.child});

  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Badge.count(
      count: count,
      isLabelVisible: count > 0,
      backgroundColor: DevozPalette.primary,
      textColor: Colors.white,
      child: child,
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.session,
    required this.outlet,
    required this.online,
    required this.counts,
    required this.currentIndex,
    required this.onSelect,
    required this.onSignOut,
  });

  final DeviceSession session;
  final CachedOutlet? outlet;
  final bool? online;
  final OutboxCounts counts;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 252,
      color: DevozPalette.surface,
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: DevozMark(size: 34),
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: DevozPalette.canvas, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: DevozPalette.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.tablet_android_rounded, size: 20, color: context.colors.onPrimaryContainer),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        outlet?.name ?? session.outletName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleSmall?.copyWith(color: DevozPalette.ink, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        session.deviceName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(fontSize: 12.5, color: DevozPalette.inkSoft),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _SideNavItem(
            icon: Icons.space_dashboard_outlined,
            selectedIcon: Icons.space_dashboard_rounded,
            label: 'Ringkasan',
            selected: currentIndex == 0,
            onTap: () => onSelect(0),
          ),
          const SizedBox(height: 6),
          _SideNavItem(
            icon: Icons.storefront_outlined,
            selectedIcon: Icons.storefront_rounded,
            label: 'Menu',
            selected: currentIndex == 1,
            onTap: () => onSelect(1),
          ),
          const SizedBox(height: 6),
          _SideNavItem(
            icon: Icons.receipt_long_outlined,
            selectedIcon: Icons.receipt_long_rounded,
            label: 'Pesanan',
            selected: currentIndex == 2,
            onTap: () => onSelect(2),
          ),
          const SizedBox(height: 6),
          _SideNavItem(
            icon: Icons.sync_rounded,
            label: 'Sinkronisasi',
            selected: currentIndex == 3,
            badgeCount: counts.unsynced,
            onTap: () => onSelect(3),
          ),
          const Spacer(),
          const Divider(height: 1),
          const SizedBox(height: 12),
          if (online != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: StatusPill(
                label: online! ? 'Online' : 'Mode offline',
                icon: online! ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                foreground: online! ? context.statusColors.success : DevozPalette.inkSoft,
                background: online! ? context.statusColors.successContainer : DevozPalette.neutralContainer,
              ),
            ),
          const SizedBox(height: 10),
          _SideNavItem(
            icon: Icons.logout_rounded,
            label: 'Keluar',
            destructive: true,
            selected: false,
            onTap: onSignOut,
          ),
        ],
      ),
    );
  }
}

class _SideNavItem extends StatelessWidget {
  const _SideNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.selectedIcon,
    this.badgeCount = 0,
    this.destructive = false,
  });

  final IconData icon;
  final IconData? selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final status = context.statusColors;
    final Color foreground;
    if (destructive) {
      foreground = DevozPalette.inkSoft;
    } else if (selected) {
      foreground = scheme.onPrimaryContainer;
    } else {
      foreground = DevozPalette.inkSoft;
    }

    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? DevozPalette.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(selected && selectedIcon != null ? selectedIcon : icon, size: 21, color: foreground),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: DevozTheme.bodyFont,
                        fontSize: 14.5,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: foreground,
                      ),
                    ),
                  ),
                  if (badgeCount > 0)
                    StatusPill(
                      label: '$badgeCount',
                      dense: true,
                      foreground: status.onWarningContainer,
                      background: status.warningContainer,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileHeader extends StatelessWidget {
  const _MobileHeader({
    required this.session,
    required this.outlet,
    required this.online,
    required this.onSignOut,
  });

  final DeviceSession session;
  final CachedOutlet? outlet;
  final bool? online;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      color: DevozPalette.canvas,
      child: Row(
        children: [
          const DevozMark(size: 30, showWordmark: false),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  outlet?.name ?? session.outletName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleSmall?.copyWith(color: DevozPalette.ink, fontWeight: FontWeight.w600),
                ),
                Text(
                  session.deviceName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall?.copyWith(fontSize: 12.5, color: DevozPalette.inkSoft),
                ),
              ],
            ),
          ),
          if (online != null)
            StatusPill(
              label: online! ? 'Online' : 'Offline',
              icon: online! ? Icons.wifi_rounded : Icons.wifi_off_rounded,
              foreground: online! ? context.statusColors.success : DevozPalette.inkSoft,
              background: online! ? context.statusColors.successContainer : DevozPalette.neutralContainer,
              dense: true,
            ),
          PopupMenuButton<String>(
            tooltip: 'Menu lainnya',
            icon: const Icon(Icons.more_vert_rounded, color: DevozPalette.inkSoft),
            onSelected: (value) {
              if (value == 'logout') onSignOut();
            },
            itemBuilder: (context) => const [
              PopupMenuItem<String>(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout_rounded, size: 18, color: DevozPalette.inkSoft),
                    SizedBox(width: 10),
                    Text('Keluar'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
