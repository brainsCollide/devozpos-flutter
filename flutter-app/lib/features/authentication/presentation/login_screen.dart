import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/config/app_config.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/devoz_mark.dart';
import 'package:devoz_pos/shared/widgets/field_label.dart';
import 'package:devoz_pos/shared/widgets/inline_notice.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final TextEditingController _server = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final FocusNode _emailFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();

  bool _obscure = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prefillServer();
  }

  @override
  void dispose() {
    _server.dispose();
    _email.dispose();
    _password.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _prefillServer() async {
    if (_server.text.isNotEmpty) return;
    String? saved;
    try {
      saved = await ref.read(sessionStoreProvider).readBaseUrl();
    } on Object {
      saved = null;
    }
    if (!mounted) return;
    final initial = saved ?? AppConfig.defaultApiBaseUrl;
    if (initial.isNotEmpty && _server.text.isEmpty) {
      setState(() => _server.text = initial);
    }
  }

  Future<void> _submit() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();

    final origin = AppConfig.parseServerOrigin(_server.text);
    final email = _email.text.trim();
    final password = _password.text;

    if (origin == null) {
      setState(() => _error = 'Alamat server tidak valid. Gunakan alamat HTTPS, mis. https://pos.restoran.id');
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Masukkan email owner yang valid.');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = 'Password owner wajib diisi.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await ref.read(authControllerProvider.notifier).signInOwner(
            origin: origin,
            email: email,
            password: password,
          );
    } on AppException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object {
      if (mounted) setState(() => _error = 'Terjadi kesalahan tak terduga. Coba lagi.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider).value;
    final notice = switch (auth) {
      AuthSessionExpired(:final message) => message,
      AuthSignedOut(message: final message) when message != null && message.isNotEmpty => message,
      _ => null,
    };

    return Scaffold(
      backgroundColor: DevozPalette.surface,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 980;
          if (wide) {
            return Row(
              children: [
                const Expanded(flex: 11, child: _BrandPanel()),
                Expanded(
                  flex: 10,
                  child: ColoredBox(
                    color: DevozPalette.surface,
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 40),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: _buildForm(notice),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }

          return SafeArea(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _MobileBrandHeader(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
                    child: _buildForm(notice),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildForm(String? notice) {
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Masuk sebagai owner', style: context.text.headlineLarge),
          const SizedBox(height: 8),
          Text(
            'Akun owner dipakai sekali untuk mendaftarkan perangkat kasir ini. Kasir nanti masuk dengan PIN masing-masing.',
            style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft, height: 1.55),
          ),
          if (notice != null) ...[
            const SizedBox(height: 18),
            InlineNotice(
              title: 'Sesi berakhir',
              message: notice,
              tone: NoticeTone.warning,
              icon: Icons.lock_clock_outlined,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 18),
            InlineNotice(
              message: _error!,
              tone: NoticeTone.danger,
              icon: Icons.error_outline_rounded,
            ),
          ],
          const SizedBox(height: 24),
          const FieldLabel('Alamat server'),
          TextField(
            controller: _server,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _emailFocus.requestFocus(),
            decoration: const InputDecoration(
              hintText: 'https://pos.restoran.id',
              prefixIcon: Icon(Icons.link_rounded),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Alamat dashboard DevOz POS (HTTPS).',
            style: context.text.bodySmall?.copyWith(fontSize: 13, color: DevozPalette.inkFaint),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Email owner'),
          TextField(
            controller: _email,
            focusNode: _emailFocus,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _passwordFocus.requestFocus(),
            decoration: const InputDecoration(
              hintText: 'owner@restoran.id',
              prefixIcon: Icon(Icons.alternate_email_rounded),
            ),
          ),
          const SizedBox(height: 16),
          const FieldLabel('Password'),
          TextField(
            controller: _password,
            focusNode: _passwordFocus,
            obscureText: _obscure,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: 'Password akun owner',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Tampilkan password' : 'Sembunyikan password',
                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: 24),
          AppButton(
            label: 'Masuk & atur perangkat',
            icon: Icons.arrow_forward_rounded,
            loading: _loading,
            onPressed: _submit,
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(Icons.verified_user_outlined, size: 16, color: DevozPalette.inkFaint),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Token perangkat berlaku 365 hari dan disimpan terenkripsi. Password tidak pernah disimpan di perangkat.',
                  style: context.text.bodySmall?.copyWith(fontSize: 13, height: 1.45, color: DevozPalette.inkSoft),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: DevozPalette.navy,
        borderRadius: BorderRadius.horizontal(right: Radius.circular(40)),
      ),
      padding: const EdgeInsets.fromLTRB(56, 48, 56, 44),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DevozMark(size: 40, onDark: true),
          const Spacer(),
          Text(
            'Kasir yang tetap jalan saat internet putus.',
            style: TextStyle(
              fontFamily: DevozTheme.headingFont,
              fontSize: 46,
              height: 1.08,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.4,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'DevOz POS menyimpan transaksi di perangkat lebih dulu, lalu menyinkronkannya ke server begitu koneksi kembali.',
            style: TextStyle(
              fontFamily: DevozTheme.bodyFont,
              fontSize: 17,
              height: 1.55,
              fontWeight: FontWeight.w400,
              color: Color(0xFFB9C7E6),
            ),
          ),
          const SizedBox(height: 40),
          const _BrandFeature(
            icon: Icons.wifi_off_rounded,
            text: 'Transaksi tetap tersimpan di perangkat saat offline.',
          ),
          const SizedBox(height: 16),
          const _BrandFeature(
            icon: Icons.receipt_long_rounded,
            text: 'Shift, order, dan pembayaran dalam satu alur.',
          ),
          const SizedBox(height: 16),
          const _BrandFeature(
            icon: Icons.verified_user_outlined,
            text: 'Token perangkat disimpan terenkripsi di Android Keystore.',
          ),
          const Spacer(),
          const Text(
            'APLIKASI KASIR ANDROID  ·  OFFLINE-FIRST',
            style: TextStyle(
              fontFamily: DevozTheme.bodyFont,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.4,
              color: Color(0xFF8296BE),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandFeature extends StatelessWidget {
  const _BrandFeature({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 20, color: const Color(0xFFD6E2FF)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontFamily: DevozTheme.bodyFont,
              fontSize: 15.5,
              height: 1.45,
              fontWeight: FontWeight.w500,
              color: Color(0xFFE3EAF9),
            ),
          ),
        ),
      ],
    );
  }
}

class _MobileBrandHeader extends StatelessWidget {
  const _MobileBrandHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: DevozPalette.navy,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DevozMark(size: 32, onDark: true),
          const SizedBox(height: 20),
          Text(
            'Kasir yang tetap jalan saat internet putus.',
            style: TextStyle(
              fontFamily: DevozTheme.headingFont,
              fontSize: 26,
              height: 1.12,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Transaksi tersimpan di perangkat lebih dulu, lalu sinkron otomatis.',
            style: TextStyle(
              fontFamily: DevozTheme.bodyFont,
              fontSize: 14.5,
              height: 1.5,
              color: Color(0xFFB9C7E6),
            ),
          ),
        ],
      ),
    );
  }
}
