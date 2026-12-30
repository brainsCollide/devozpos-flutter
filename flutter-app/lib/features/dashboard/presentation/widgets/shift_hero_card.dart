import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/local_summary_repository.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/utilities/dates.dart';
import 'package:devoz_pos/shared/utilities/money.dart';

/// Signature panel: shift state on the left, today's local sales on the right.
class ShiftHeroCard extends StatelessWidget {
  const ShiftHeroCard({
    super.key,
    required this.summary,
    required this.openShift,
  });

  final LocalDaySummary summary;
  final LocalShift? openShift;

  @override
  Widget build(BuildContext context) {
    final shift = openShift;
    final isOpen = shift != null;

    return Container(
      decoration: BoxDecoration(
        color: DevozPalette.primary,
        borderRadius: BorderRadius.circular(24),
      ),
      padding: const EdgeInsets.all(22),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 620;

          final shiftBlock = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'SHIFT',
                      style: TextStyle(
                        fontFamily: DevozTheme.bodyFont,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: isOpen ? DevozPalette.navy : Colors.white,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isOpen ? const Color(0xFF5FE3B4) : DevozPalette.inkFaint,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isOpen ? 'Aktif' : 'Belum dibuka',
                          style: TextStyle(
                            fontFamily: DevozTheme.bodyFont,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                            color: isOpen ? Colors.white : DevozPalette.inkSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                isOpen ? 'Shift sedang berjalan' : 'Belum ada shift terbuka',
                style: const TextStyle(
                  fontFamily: DevozTheme.headingFont,
                  fontSize: 25,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isOpen
                    ? 'Dibuka ${formatTime(shift.openedAt)} · modal awal ${formatRupiah(shift.openingCash)}'
                    : 'Penjualan tunai memerlukan shift aktif. Pembukaan shift hadir pada pembaruan berikutnya.',
                style: const TextStyle(
                  fontFamily: DevozTheme.bodyFont,
                  fontSize: 14,
                  height: 1.5,
                  color: Color(0xFFD7E3FF),
                ),
              ),
            ],
          );

          final salesBlock = Column(
            crossAxisAlignment: wide ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Penjualan lunas hari ini',
                style: TextStyle(
                  fontFamily: DevozTheme.bodyFont,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFFC9D9FF),
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  formatRupiah(summary.salesTotal),
                  style: const TextStyle(
                    fontFamily: DevozTheme.headingFont,
                    fontSize: 38,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.0,
                    color: Colors.white,
                    fontFeatures: DevozTheme.tabular,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${summary.transactionCount} transaksi · data lokal perangkat',
                style: const TextStyle(
                  fontFamily: DevozTheme.bodyFont,
                  fontSize: 13,
                  height: 1.4,
                  color: Color(0xFFC9D9FF),
                ),
              ),
            ],
          );

          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: shiftBlock),
                const SizedBox(width: 28),
                salesBlock,
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              shiftBlock,
              const SizedBox(height: 22),
              Container(height: 1, color: Colors.white.withValues(alpha: 0.18)),
              const SizedBox(height: 18),
              salesBlock,
            ],
          );
        },
      ),
    );
  }
}
