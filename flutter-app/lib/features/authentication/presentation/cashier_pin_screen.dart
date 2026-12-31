import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/app/data_providers.dart';
import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/utilities/labels.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/empty_state.dart';
import 'package:devoz_pos/shared/widgets/inline_notice.dart';
import 'package:devoz_pos/shared/widgets/section_card.dart';

/// Local employee sign-in: pick any active employee (`owner`, `kasir`, or
/// `pelayan`) and verify their PIN against the scrypt `pin_hash` delivered by
/// `sync/pull`. Works offline. The PIN never leaves memory and is never stored.
class CashierPinScreen extends ConsumerStatefulWidget {
  const CashierPinScreen({super.key});

  @override
  ConsumerState<CashierPinScreen> createState() => _CashierPinScreenState();
}

class _CashierPinScreenState extends ConsumerState<CashierPinScreen> {
  static const int _minPinLength = 4;
  static const int _maxPinLength = 6;
  static const int _attemptsBeforeCooldown = 5;
  static const Duration _cooldown = Duration(seconds: 30);

  CachedEmployee? _employee;
  String _pin = '';
  String? _error;
  int _failedAttempts = 0;
  DateTime? _lockedUntil;
  bool _verifying = false;
  Timer? _cooldownTicker;

  @override
  void dispose() {
    _cooldownTicker?.cancel();
    super.dispose();
  }

  bool get _locked {
    final until = _lockedUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  void _chooseEmployee(CachedEmployee employee) {
    setState(() {
      _employee = employee;
      _pin = '';
      _error = null;
      _failedAttempts = 0;
      _lockedUntil = null;
    });
  }

  void _backToList() {
    _cooldownTicker?.cancel();
    _cooldownTicker = null;
    setState(() {
      _employee = null;
      _pin = '';
      _error = null;
      _failedAttempts = 0;
      _lockedUntil = null;
      _verifying = false;
    });
  }

  void _pressDigit(String digit) {
    if (_verifying || _locked) return;
    if (_pin.length >= _maxPinLength) return;
    setState(() {
      _pin += digit;
      _error = null;
    });
  }

  void _pressBackspace() {
    if (_verifying || _locked) return;
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  Future<void> _verify() async {
    final employee = _employee;
    if (employee == null || _verifying || _locked) return;
    if (_pin.length < _minPinLength) {
      setState(() => _error = 'PIN terdiri dari $_minPinLength–$_maxPinLength angka.');
      return;
    }

    setState(() {
      _verifying = true;
      _error = null;
    });

    // Let the spinner paint before the (CPU-bound) scrypt check runs.
    await Future<void>.delayed(const Duration(milliseconds: 16));
    if (!mounted) return;

    final pin = _pin;
    final pinHash = employee.pinHash;
    var ok = false;
    if (pinHash.isNotEmpty) {
      try {
        ok = ref.read(pinVerifierProvider).verify(pin: pin, pinHash: pinHash);
      } on Object {
        ok = false;
      }
    }
    if (!mounted) return;

    if (ok) {
      await ref.read(cashierRepositoryProvider).select(
            employeeId: employee.id,
            name: employee.name,
            role: employee.role,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
      return;
    }

    _registerFailedAttempt();
  }

  void _registerFailedAttempt() {
    final attempts = _failedAttempts + 1;
    if (attempts >= _attemptsBeforeCooldown) {
      _lockedUntil = DateTime.now().add(_cooldown);
      _failedAttempts = 0;
      _startCooldownTicker();
      setState(() {
        _verifying = false;
        _pin = '';
        _error = 'Terlalu banyak percobaan. Coba lagi dalam ${_cooldown.inSeconds} detik.';
      });
      return;
    }
    setState(() {
      _verifying = false;
      _pin = '';
      _failedAttempts = attempts;
      _error = 'PIN salah. Sisa percobaan: ${_attemptsBeforeCooldown - attempts}.';
    });
  }

  void _startCooldownTicker() {
    _cooldownTicker?.cancel();
    _cooldownTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final until = _lockedUntil;
      if (until == null || !DateTime.now().isBefore(until)) {
        timer.cancel();
        _cooldownTicker = null;
        setState(() {
          _lockedUntil = null;
          _error = null;
        });
        return;
      }
      final seconds = until.difference(DateTime.now()).inSeconds + 1;
      setState(() => _error = 'Terlalu banyak percobaan. Coba lagi dalam $seconds detik.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final employee = _employee;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Kembali',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (employee == null) {
              Navigator.of(context).maybePop();
            } else {
              _backToList();
            }
          },
        ),
        title: Text(employee == null ? 'Pilih karyawan' : 'Masukkan PIN'),
      ),
      body: SafeArea(
        child: employee == null ? _buildEmployeeList() : _buildPinPad(employee),
      ),
    );
  }

  Widget _buildEmployeeList() {
    final employeesAsync = ref.watch(activeEmployeesProvider);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Siapa yang sedang bertugas?',
                style: context.text.headlineSmall,
              ),
              const SizedBox(height: 6),
              Text(
                'PIN setiap karyawan diverifikasi langsung di perangkat ini memakai data karyawan terakhir yang tersinkron. PIN tidak disimpan.',
                style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft, height: 1.55),
              ),
              const SizedBox(height: 20),
              employeesAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, stackTrace) => InlineNotice(
                  message: 'Daftar karyawan gagal dibaca dari penyimpanan lokal.',
                  tone: NoticeTone.danger,
                  icon: Icons.error_outline_rounded,
                ),
                data: (employees) {
                  if (employees.isEmpty) {
                    return const SectionCard(
                      child: EmptyState(
                        icon: Icons.person_search_rounded,
                        title: 'Belum ada karyawan yang bisa dipilih',
                        message:
                            'Sinkronkan data dari layar Sinkronisasi, lalu pastikan karyawan berperan owner, kasir, atau pelayan sudah aktif di dashboard owner.',
                      ),
                    );
                  }
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 760 ? 4 : constraints.maxWidth >= 520 ? 3 : 2;
                      const spacing = 12.0;
                      final tileWidth = (constraints.maxWidth - spacing * (columns - 1)) / columns;
                      return Wrap(
                        spacing: spacing,
                        runSpacing: spacing,
                        children: [
                          for (final employee in employees)
                            SizedBox(
                              width: tileWidth,
                              child: _EmployeeTile(
                                employee: employee,
                                onTap: () => _chooseEmployee(employee),
                              ),
                            ),
                        ],
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPinPad(CachedEmployee employee) {
    final scheme = context.colors;
    final canConfirm = _pin.length >= _minPinLength && !_verifying && !_locked;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          child: Column(
            children: [
              _EmployeeAvatar(name: employee.name, size: 64),
              const SizedBox(height: 12),
              Text(employee.name, style: context.text.headlineSmall, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(
                '${employeeRoleLabel(employee.role)} · masukkan PIN $_minPinLength–$_maxPinLength angka',
                style: context.text.bodySmall?.copyWith(color: DevozPalette.inkSoft, fontSize: 13.5),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 22),
              Semantics(
                label: '${_pin.length} digit PIN dimasukkan',
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _maxPinLength; i++)
                      Container(
                        width: 14,
                        height: 14,
                        margin: const EdgeInsets.symmetric(horizontal: 7),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _pin.length ? DevozPalette.primary : Colors.transparent,
                          border: Border.all(
                            color: i < _pin.length ? DevozPalette.primary : DevozPalette.outline,
                            width: 1.8,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 40,
                child: Center(
                  child: _verifying
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Text('Memeriksa PIN…', style: context.text.bodySmall),
                          ],
                        )
                      : _error != null
                          ? Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: context.text.bodySmall?.copyWith(
                                color: scheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : const SizedBox.shrink(),
                ),
              ),
              const SizedBox(height: 6),
              _PinKeypad(
                enabled: !_verifying && !_locked,
                onDigit: _pressDigit,
                onBackspace: _pressBackspace,
              ),
              const SizedBox(height: 18),
              AppButton(
                label: 'Masuk sebagai ${employeeRoleLabel(employee.role).toLowerCase()}',
                icon: Icons.login_rounded,
                loading: _verifying,
                onPressed: canConfirm ? _verify : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmployeeTile extends StatelessWidget {
  const _EmployeeTile({required this.employee, required this.onTap});

  final CachedEmployee employee;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Pilih ${employee.name}, ${employeeRoleLabel(employee.role)}',
      child: Material(
        color: DevozPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: DevozPalette.outlineSoft),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 18),
            child: Column(
              children: [
                _EmployeeAvatar(name: employee.name, size: 52),
                const SizedBox(height: 12),
                Text(
                  employee.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: context.text.titleMedium,
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: DevozPalette.neutralContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    employeeRoleLabel(employee.role),
                    style: TextStyle(
                      fontFamily: DevozTheme.bodyFont,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                      color: DevozPalette.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmployeeAvatar extends StatelessWidget {
  const _EmployeeAvatar({required this.name, required this.size});

  final String name;
  final double size;

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.characters.first.toUpperCase();
    return (parts.first.characters.first + parts[1].characters.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: DevozPalette.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: Text(
        _initials,
        style: TextStyle(
          fontFamily: DevozTheme.headingFont,
          fontSize: size * 0.36,
          fontWeight: FontWeight.w700,
          color: context.colors.onPrimaryContainer,
        ),
      ),
    );
  }
}

class _PinKeypad extends StatelessWidget {
  const _PinKeypad({required this.enabled, required this.onDigit, required this.onBackspace});

  final bool enabled;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    Widget digit(String value) => _KeypadKey(
          enabled: enabled,
          onTap: () => onDigit(value),
          semanticLabel: 'Angka $value',
          child: Text(
            value,
            style: const TextStyle(
              fontFamily: DevozTheme.headingFont,
              fontSize: 24,
              fontWeight: FontWeight.w600,
              color: DevozPalette.ink,
            ),
          ),
        );

    Widget iconKey({required IconData icon, required String label, VoidCallback? onTap}) => _KeypadKey(
          enabled: enabled && onTap != null,
          onTap: onTap,
          semanticLabel: label,
          child: Icon(icon, size: 24, color: DevozPalette.inkSoft),
        );

    return Column(
      children: [
        Row(children: [Expanded(child: digit('1')), const SizedBox(width: 12), Expanded(child: digit('2')), const SizedBox(width: 12), Expanded(child: digit('3'))]),
        const SizedBox(height: 12),
        Row(children: [Expanded(child: digit('4')), const SizedBox(width: 12), Expanded(child: digit('5')), const SizedBox(width: 12), Expanded(child: digit('6'))]),
        const SizedBox(height: 12),
        Row(children: [Expanded(child: digit('7')), const SizedBox(width: 12), Expanded(child: digit('8')), const SizedBox(width: 12), Expanded(child: digit('9'))]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: iconKey(icon: Icons.backspace_outlined, label: 'Hapus satu angka', onTap: onBackspace)),
          const SizedBox(width: 12),
          Expanded(child: digit('0')),
          const SizedBox(width: 12),
          const Expanded(child: SizedBox(height: 60)),
        ]),
      ],
    );
  }
}

class _KeypadKey extends StatelessWidget {
  const _KeypadKey({
    required this.enabled,
    required this.onTap,
    required this.semanticLabel,
    required this.child,
  });

  final bool enabled;
  final VoidCallback? onTap;
  final String semanticLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Material(
          color: DevozPalette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: DevozPalette.outlineSoft),
          ),
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(height: 60, child: Center(child: child)),
          ),
        ),
      ),
    );
  }
}
