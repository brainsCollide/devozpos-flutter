import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/utilities/money.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/devoz_mark.dart';
import 'package:devoz_pos/shared/widgets/empty_state.dart';
import 'package:devoz_pos/shared/widgets/field_label.dart';
import 'package:devoz_pos/shared/widgets/inline_notice.dart';
import 'package:devoz_pos/shared/widgets/section_card.dart';

class DeviceSetupScreen extends ConsumerStatefulWidget {
  const DeviceSetupScreen({super.key});

  @override
  ConsumerState<DeviceSetupScreen> createState() => _DeviceSetupScreenState();
}

class _DeviceSetupScreenState extends ConsumerState<DeviceSetupScreen> {
  final TextEditingController _deviceName = TextEditingController(text: 'Perangkat Kasir');

  List<OutletDto>? _outlets;
  bool _loadingOutlets = true;
  String? _loadError;
  String? _selectedOutletId;
  bool _registering = false;
  String? _registerError;
  bool _nameTouched = false;

  @override
  void initState() {
    super.initState();
    _loadOutlets();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_nameTouched) {
      final width = MediaQuery.sizeOf(context).width;
      _deviceName.text = width >= 720 ? 'Tablet Kasir' : 'Ponsel Kasir';
    }
  }

  @override
  void dispose() {
    _deviceName.dispose();
    super.dispose();
  }

  Future<void> _loadOutlets() async {
    setState(() {
      _loadingOutlets = true;
      _loadError = null;
    });
    try {
      final outlets = await ref.read(authControllerProvider.notifier).loadOutlets();
      if (!mounted) return;
      setState(() {
        _outlets = outlets;
        _loadingOutlets = false;
        _selectedOutletId ??= outlets.length == 1 ? outlets.first.id : null;
      });
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        if (mounted) setState(() => _loadingOutlets = false);
        await ref
            .read(authControllerProvider.notifier)
            .expireProvisioning('Sesi owner berakhir. Silakan masuk lagi untuk melanjutkan.');
        return;
      }
      if (mounted) {
        setState(() {
          _loadingOutlets = false;
          _loadError = error.message;
        });
      }
    } on AppException catch (error) {
      if (mounted) {
        setState(() {
          _loadingOutlets = false;
          _loadError = error.message;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _loadingOutlets = false;
          _loadError = 'Daftar outlet gagal dimuat. Coba lagi.';
        });
      }
    }
  }

  OutletDto? _selectedOutlet() {
    final outlets = _outlets;
    if (outlets == null) return null;
    for (final outlet in outlets) {
      if (outlet.id == _selectedOutletId) return outlet;
    }
    return null;
  }

  Future<void> _register() async {
    if (_registering) return;
    FocusScope.of(context).unfocus();

    final outlet = _selectedOutlet();
    if (outlet == null) {
      setState(() => _registerError = 'Pilih outlet untuk perangkat ini.');
      return;
    }
    if (_deviceName.text.trim().isEmpty) {
      setState(() => _registerError = 'Nama perangkat wajib diisi.');
      return;
    }

    setState(() {
      _registering = true;
      _registerError = null;
    });

    try {
      await ref.read(authControllerProvider.notifier).registerDevice(
            outlet: outlet,
            deviceName: _deviceName.text,
          );
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await ref
            .read(authControllerProvider.notifier)
            .expireProvisioning('Sesi owner berakhir. Silakan masuk lagi untuk mendaftarkan perangkat.');
        return;
      }
      if (mounted) setState(() => _registerError = error.message);
    } on AppException catch (error) {
      if (mounted) setState(() => _registerError = error.message);
    } on Object {
      if (mounted) setState(() => _registerError = 'Perangkat gagal didaftarkan. Coba lagi.');
    } finally {
      if (mounted) setState(() => _registering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider).value;
    final ownerEmail = auth is AuthOwnerSignedIn ? auth.ownerEmail : null;
    final compact = MediaQuery.sizeOf(context).width < 640;

    return Scaffold(
      appBar: AppBar(
        title: const DevozMark(size: 28),
        titleSpacing: 20,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              onPressed: _registering ? null : () => ref.read(authControllerProvider.notifier).signOut(),
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: const Text('Ganti akun'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: compact ? 16 : 32, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _StepBadge(label: 'LANGKAH 2 DARI 2'),
                  const SizedBox(height: 14),
                  Text('Pilih outlet & nama perangkat', style: context.text.headlineLarge),
                  const SizedBox(height: 8),
                  Text(
                    'Perangkat kasir akan terhubung ke outlet ini. Setelah didaftarkan, server memberi token perangkat dan aplikasi siap dipakai walau offline.',
                    style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft, height: 1.55),
                  ),
                  if (ownerEmail != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.alternate_email_rounded, size: 16, color: DevozPalette.inkSoft),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Masuk sebagai $ownerEmail',
                            style: context.text.labelMedium?.copyWith(color: DevozPalette.inkSoft),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 22),
                  SectionCard(
                    padding: const EdgeInsets.all(18),
                    child: _buildOutletSection(),
                  ),
                  const SizedBox(height: 16),
                  SectionCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FieldLabel('Nama perangkat'),
                        TextField(
                          controller: _deviceName,
                          maxLength: 80,
                          textInputAction: TextInputAction.done,
                          onChanged: (_) => _nameTouched = true,
                          onSubmitted: (_) => _register(),
                          decoration: const InputDecoration(
                            hintText: 'mis. Tablet Kasir Depan',
                            prefixIcon: Icon(Icons.tablet_android_rounded),
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 12),
                        const InlineNotice(
                          tone: NoticeTone.info,
                          icon: Icons.key_rounded,
                          message:
                              'Token perangkat hanya diberikan sekali oleh server (berlaku 365 hari) dan disimpan terenkripsi di perangkat ini.',
                        ),
                      ],
                    ),
                  ),
                  if (_registerError != null) ...[
                    const SizedBox(height: 16),
                    InlineNotice(
                      message: _registerError!,
                      tone: NoticeTone.danger,
                      icon: Icons.error_outline_rounded,
                    ),
                  ],
                  const SizedBox(height: 22),
                  AppButton(
                    label: 'Daftarkan & mulai',
                    icon: Icons.check_circle_outline_rounded,
                    loading: _registering,
                    onPressed: _register,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOutletSection() {
    if (_loadingOutlets) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Row(
          children: [
            SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2)),
            SizedBox(width: 12),
            Text('Memuat outlet…'),
          ],
        ),
      );
    }

    if (_loadError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InlineNotice(
            message: _loadError!,
            tone: NoticeTone.danger,
            icon: Icons.error_outline_rounded,
          ),
          const SizedBox(height: 12),
          AppButton(
            label: 'Coba lagi',
            variant: AppButtonVariant.secondary,
            icon: Icons.refresh_rounded,
            compact: true,
            expand: false,
            onPressed: _loadOutlets,
          ),
        ],
      );
    }

    final outlets = _outlets ?? const <OutletDto>[];
    if (outlets.isEmpty) {
      return const EmptyState(
        icon: Icons.storefront_outlined,
        title: 'Belum ada outlet',
        message: 'Tambahkan outlet di dashboard owner terlebih dahulu, lalu muat ulang halaman ini.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Outlet', style: context.text.titleMedium)),
            Text('${outlets.length} tersedia', style: context.text.labelMedium?.copyWith(color: DevozPalette.inkSoft)),
          ],
        ),
        const SizedBox(height: 12),
        for (final outlet in outlets) ...[
          _OutletTile(
            outlet: outlet,
            selected: outlet.id == _selectedOutletId,
            onTap: _registering ? null : () => setState(() => _selectedOutletId = outlet.id),
          ),
          if (outlet != outlets.last) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _StepBadge extends StatelessWidget {
  const _StepBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: DevozPalette.primaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: DevozTheme.bodyFont,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: context.colors.onPrimaryContainer,
        ),
      ),
    );
  }
}

class _OutletTile extends StatelessWidget {
  const _OutletTile({required this.outlet, required this.selected, this.onTap});

  final OutletDto outlet;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final tax = 'Pajak ${formatBasisPointsAsPercent(outlet.taxBp)}${outlet.taxInclusive ? ' (termasuk harga)' : ''}';
    final service = 'Service ${formatBasisPointsAsPercent(outlet.serviceBp)}';
    final rounding = outlet.roundTo > 1 ? ' · Pembulatan ${formatRupiah(outlet.roundTo)}' : '';

    return Semantics(
      button: true,
      selected: selected,
      label: 'Pilih outlet ${outlet.name}',
      child: Material(
        color: selected ? DevozPalette.primaryContainer : DevozPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? DevozPalette.primary : DevozPalette.outlineSoft,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? DevozPalette.primary : Colors.transparent,
                    border: Border.all(
                      color: selected ? DevozPalette.primary : DevozPalette.outline,
                      width: 2,
                    ),
                  ),
                  child: selected ? const Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(outlet.name, style: context.text.titleMedium),
                      const SizedBox(height: 3),
                      Text(
                        '$service · $tax$rounding',
                        style: context.text.bodySmall?.copyWith(color: DevozPalette.inkSoft, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                if (selected) Icon(Icons.storefront_rounded, size: 20, color: scheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
