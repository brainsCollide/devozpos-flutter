const _weekdays = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
const _monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
const _monthsLong = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

String _two(int value) => value.toString().padLeft(2, '0');

/// Local time for display; stored timestamps are UTC.
DateTime toLocal(DateTime value) => value.toLocal();

/// `Selasa, 30 Desember 2026`
String formatFullDate(DateTime value) {
  final local = value.toLocal();
  return '${_weekdays[local.weekday - 1]}, ${local.day} ${_monthsLong[local.month - 1]} ${local.year}';
}

/// `30 Des 2026`
String formatShortDate(DateTime value) {
  final local = value.toLocal();
  return '${local.day} ${_monthsShort[local.month - 1]} ${local.year}';
}

/// `14:05`
String formatTime(DateTime value) {
  final local = value.toLocal();
  return '${_two(local.hour)}:${_two(local.minute)}';
}

/// `30 Des 2026 · 14:05`
String formatDateTime(DateTime value) {
  return '${formatShortDate(value)} · ${formatTime(value)}';
}

/// `baru saja`, `5 menit lalu`, `2 jam lalu`, otherwise the date.
String formatRelative(DateTime value, DateTime now) {
  final diff = now.toUtc().difference(value.toUtc());
  if (diff.isNegative || diff.inSeconds < 45) return 'baru saja';
  if (diff.inMinutes < 60) return '${diff.inMinutes} menit lalu';
  if (diff.inHours < 24) return '${diff.inHours} jam lalu';
  if (diff.inDays < 7) return '${diff.inDays} hari lalu';
  return formatShortDate(value);
}

/// Start of the local calendar day, returned in UTC.
DateTime startOfLocalDayUtc(DateTime instant) {
  final local = instant.toLocal();
  return DateTime(local.year, local.month, local.day).toUtc();
}

/// Start of the next local calendar day, returned in UTC.
DateTime startOfNextLocalDayUtc(DateTime instant) {
  final local = instant.toLocal();
  return DateTime(local.year, local.month, local.day + 1).toUtc();
}

/// `2 hari 4 jam` style duration for subscription countdowns.
String formatDaysLeft(int days) {
  if (days <= 0) return 'hari ini';
  if (days == 1) return '1 hari';
  return '$days hari';
}
