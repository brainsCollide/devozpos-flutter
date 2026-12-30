import 'package:devoz_pos/core/sync/outbox_state.dart';

String employeeRoleLabel(String role) => switch (role) {
      'owner' => 'Owner',
      'kasir' => 'Kasir',
      'pelayan' => 'Pelayan',
      _ => role,
    };

String outboxTypeLabel(String type) => switch (type) {
      'shift.open' => 'Buka shift',
      'shift.close' => 'Tutup shift',
      'cash.in' => 'Kas masuk',
      'cash.out' => 'Kas keluar',
      'order.create' => 'Order baru',
      'order.add_items' => 'Tambah item',
      'payment.add' => 'Pembayaran',
      'item.void' => 'Void item',
      'order.refund' => 'Refund',
      _ => type,
    };

String outboxStateLabel(OutboxState state) => switch (state) {
      OutboxState.pending => 'Menunggu',
      OutboxState.syncing => 'Dikirim',
      OutboxState.synced => 'Terkirim',
      OutboxState.failed => 'Gagal',
      OutboxState.requiresReview => 'Perlu ditinjau',
    };

String syncTriggerLabel(String trigger) => switch (trigger) {
      'manual' => 'Manual',
      'app_start' => 'Saat aplikasi dibuka',
      'connectivity' => 'Koneksi tersambung',
      'retry' => 'Jadwal coba ulang',
      'device_bound' => 'Perangkat terdaftar',
      _ => trigger,
    };

String syncOutcomeLabel(String outcome) => switch (outcome) {
      'running' => 'Berjalan',
      'success' => 'Berhasil',
      'partial' => 'Sebagian',
      'networkError' => 'Gangguan jaringan',
      'sessionExpired' => 'Sesi berakhir',
      'subscriptionExpired' => 'Langganan berakhir',
      'skippedOffline' => 'Offline',
      'failed' => 'Gagal',
      _ => outcome,
    };

String paymentMethodLabel(String method) => switch (method) {
      'cash' => 'Tunai',
      'qris' => 'QRIS',
      'transfer' => 'Transfer bank',
      _ => method,
    };
