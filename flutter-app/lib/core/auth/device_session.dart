/// A bound cashier device. Persisted encrypted on the device; the owner token
/// used during provisioning is never stored.
class DeviceSession {
  const DeviceSession({
    required this.baseUrl,
    required this.token,
    required this.tenantId,
    required this.deviceId,
    required this.outletId,
    required this.deviceName,
    required this.outletName,
    required this.boundAt,
    required this.expiresAt,
  });

  final String baseUrl;
  final String token;
  final String tenantId;
  final String deviceId;
  final String outletId;
  final String deviceName;
  final String outletName;
  final DateTime boundAt;
  final DateTime expiresAt;

  Uri get origin => Uri.parse(baseUrl);

  bool isExpiredAt(DateTime now) => !expiresAt.isAfter(now.toUtc());

  bool expiresSoonAt(DateTime now) =>
      !isExpiredAt(now) && expiresAt.difference(now.toUtc()) <= const Duration(days: 30);

  String get shortDeviceId => deviceId.length >= 8 ? deviceId.substring(0, 8) : deviceId;

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'token': token,
        'tenantId': tenantId,
        'deviceId': deviceId,
        'outletId': outletId,
        'deviceName': deviceName,
        'outletName': outletName,
        'boundAt': boundAt.toUtc().toIso8601String(),
        'expiresAt': expiresAt.toUtc().toIso8601String(),
      };

  factory DeviceSession.fromJson(Map<String, dynamic> json) {
    return DeviceSession(
      baseUrl: json['baseUrl'] as String,
      token: json['token'] as String,
      tenantId: json['tenantId'] as String,
      deviceId: json['deviceId'] as String,
      outletId: json['outletId'] as String,
      deviceName: json['deviceName'] as String,
      outletName: json['outletName'] as String,
      boundAt: DateTime.parse(json['boundAt'] as String).toUtc(),
      expiresAt: DateTime.parse(json['expiresAt'] as String).toUtc(),
    );
  }
}
