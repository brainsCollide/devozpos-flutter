import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/utils/clock.dart';

/// The cashier currently operating this device. Only the employee id, name and
/// role are stored — never the PIN.
class CashierInfo {
  const CashierInfo({
    required this.employeeId,
    required this.name,
    required this.role,
    required this.selectedAt,
  });

  final String employeeId;
  final String name;
  final String role;
  final DateTime selectedAt;

  Map<String, dynamic> toJson() => {
        'employeeId': employeeId,
        'name': name,
        'role': role,
        'selectedAt': selectedAt.toUtc().toIso8601String(),
      };

  static CashierInfo? fromJson(Map<String, dynamic> json) {
    final employeeId = json['employeeId'];
    final name = json['name'];
    final role = json['role'];
    final selectedAt = json['selectedAt'];
    if (employeeId is! String || name is! String || role is! String || selectedAt is! String) {
      return null;
    }
    final parsed = DateTime.tryParse(selectedAt);
    if (parsed == null) return null;
    return CashierInfo(employeeId: employeeId, name: name, role: role, selectedAt: parsed.toUtc());
  }
}

class CashierRepository {
  CashierRepository(this._db, {required this.clock});

  static const String currentCashierKey = 'current_cashier';

  final AppDatabase _db;
  final Clock clock;

  Stream<CashierInfo?> watchCurrent() {
    return (_db.select(_db.kvRows)..where((t) => t.key.equals(currentCashierKey)))
        .watchSingleOrNull()
        .map((row) => row == null ? null : _decode(row.value));
  }

  Future<CashierInfo?> getCurrent() async {
    final row = await (_db.select(_db.kvRows)..where((t) => t.key.equals(currentCashierKey))).getSingleOrNull();
    return row == null ? null : _decode(row.value);
  }

  Future<void> select({required String employeeId, required String name, required String role}) {
    final now = clock();
    final info = CashierInfo(employeeId: employeeId, name: name, role: role, selectedAt: now);
    return _db.into(_db.kvRows).insertOnConflictUpdate(
          KvRowsCompanion.insert(key: currentCashierKey, value: jsonEncode(info.toJson()), updatedAt: now),
        );
  }

  Future<void> clear() async {
    await (_db.delete(_db.kvRows)..where((t) => t.key.equals(currentCashierKey))).go();
  }

  Stream<LocalShift?> watchOpenShift() {
    return (_db.select(_db.shifts)
          ..where((t) => t.closedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.openedAt)])
          ..limit(1))
        .watchSingleOrNull();
  }

  Stream<CachedOutlet?> watchOutlet() => _db.select(_db.cachedOutlets).watchSingleOrNull();

  CashierInfo? _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return CashierInfo.fromJson(Map<String, dynamic>.from(decoded));
    } on FormatException {
      // Corrupt value: behave as "no cashier selected".
    }
    return null;
  }
}
