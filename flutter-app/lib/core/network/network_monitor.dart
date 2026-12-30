import 'package:connectivity_plus/connectivity_plus.dart';

/// Reports whether any network transport is available.
///
/// Connectivity only tells the app that a network exists — never that the
/// server is reachable. A request can still fail while this reports online,
/// which is why the sync engine treats every transport error as retryable.
abstract interface class NetworkMonitor {
  Future<bool> checkOnline();

  Stream<bool> get changes;
}

class ConnectivityNetworkMonitor implements NetworkMonitor {
  ConnectivityNetworkMonitor({Connectivity? connectivity}) : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  static bool _isOnline(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);

  @override
  Future<bool> checkOnline() async => _isOnline(await _connectivity.checkConnectivity());

  @override
  Stream<bool> get changes => _connectivity.onConnectivityChanged.map(_isOnline).distinct();
}
