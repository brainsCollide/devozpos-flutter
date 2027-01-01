/// Receipt numbers for locally created orders.
///
/// The backend requires `receiptNo` to be unique per outlet (`400 data
/// bentrok…` otherwise, API_INTEGRATION.md §5) and offers no way to reserve a
/// number offline. The app therefore builds
///
/// ```text
/// <first 8 hex chars of the device UUID, upper-case>-<6-digit device counter>
/// e.g.  3F9A12C4-000017
/// ```
///
/// - **Same device:** unique by construction. The counter is read, incremented
///   and used inside the same SQLite transaction that inserts the order.
/// - **Different devices of one outlet:** unique as long as the 32-bit device
///   prefixes differ. Device ids are random UUID v4, so a clash needs two
///   devices of the same outlet to share the first 8 hex characters
///   (≈ 1 in 4.3 billion per pair). This is *probabilistic*, not guaranteed.
///   See docs/PHASE2_CATALOG_ORDERS.md for the safe backend-side fix.
abstract final class ReceiptNumber {
  static const int prefixLength = 8;
  static const int sequenceDigits = 6;

  static String devicePrefix(String deviceId) {
    final hex = deviceId.replaceAll('-', '').toUpperCase();
    if (hex.length < prefixLength) {
      throw ArgumentError.value(deviceId, 'deviceId', 'device id too short for a receipt prefix');
    }
    return hex.substring(0, prefixLength);
  }

  static String format({required String deviceId, required int sequence}) {
    if (sequence < 1) throw ArgumentError.value(sequence, 'sequence', 'must be >= 1');
    return '${devicePrefix(deviceId)}-${sequence.toString().padLeft(sequenceDigits, '0')}';
  }

  /// Short label for screens: `#000017`.
  static String shortLabel(String receiptNo) {
    final index = receiptNo.lastIndexOf('-');
    return index < 0 ? receiptNo : '#${receiptNo.substring(index + 1)}';
  }
}
