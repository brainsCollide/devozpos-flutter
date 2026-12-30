import 'package:uuid/uuid.dart';

/// Operation and entity ids are generated on the device (UUID v4).
abstract interface class UuidGenerator {
  String v4();
}

class UuidV4Generator implements UuidGenerator {
  const UuidV4Generator();

  static const Uuid _uuid = Uuid();

  @override
  String v4() => _uuid.v4();
}
