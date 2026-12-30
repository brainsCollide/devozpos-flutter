import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';

final authControllerProvider = AsyncNotifierProvider<AuthController, AuthState>(
  AuthController.new,
  // A failed secure-storage read is shown with a retry button, not retried
  // silently in a loop.
  retry: (retryCount, error) => null,
);

class AuthController extends AsyncNotifier<AuthState> {
  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  Future<AuthState> build() => _repository.restore();

  Future<void> signInOwner({
    required Uri origin,
    required String email,
    required String password,
  }) async {
    final next = await _repository.signInOwner(origin: origin, email: email, password: password);
    state = AsyncData(next);
  }

  Future<List<OutletDto>> loadOutlets() => _repository.loadOutlets();

  Future<void> registerDevice({required OutletDto outlet, required String deviceName}) async {
    final next = await _repository.registerDevice(outlet: outlet, deviceName: deviceName);
    state = AsyncData(next);
  }

  Future<void> signOut() async {
    final next = await _repository.signOut();
    await ref.read(cashierRepositoryProvider).clear();
    state = AsyncData(next);
  }

  Future<void> expireSession(String message) async {
    final next = await _repository.markSessionExpired(message);
    await ref.read(cashierRepositoryProvider).clear();
    state = AsyncData(next);
  }

  Future<void> expireProvisioning(String message) async {
    final next = await _repository.expireProvisioning(message);
    state = AsyncData(next);
  }

  String? get pendingOwnerEmail => _repository.pendingOwnerEmail;
}
