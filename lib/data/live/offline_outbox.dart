import 'offline_outbox_stub.dart'
    if (dart.library.js_interop) 'offline_outbox_web.dart';

class OfflineOutboxItem {
  const OfflineOutboxItem({
    required this.idempotencyKey,
    required this.actionType,
    required this.payload,
    required this.createdAtIso,
    this.retryCount = 0,
    this.lastError,
  });

  final String idempotencyKey;
  final String actionType; // e.g. 'fpi_submit' | 'production_submit'
  final Map<String, dynamic> payload;
  final String createdAtIso;
  final int retryCount;
  final String? lastError;

  Map<String, dynamic> toJson() => {
        'idempotency_key': idempotencyKey,
        'action_type': actionType,
        'payload': payload,
        'created_at_iso': createdAtIso,
        'retry_count': retryCount,
        if (lastError != null) 'last_error': lastError,
      };

  static OfflineOutboxItem fromJson(Map<String, dynamic> m) => OfflineOutboxItem(
        idempotencyKey: m['idempotency_key'] as String,
        actionType: m['action_type'] as String,
        payload: Map<String, dynamic>.from(m['payload'] as Map? ?? const {}),
        createdAtIso: (m['created_at_iso'] as String?) ?? DateTime.now().toIso8601String(),
        retryCount: (m['retry_count'] as num?)?.toInt() ?? 0,
        lastError: m['last_error'] as String?,
      );
}

class OfflineOutbox {
  const OfflineOutbox._();

  static List<OfflineOutboxItem> loadAll() => loadOfflineOutbox();

  static void enqueue(OfflineOutboxItem item) {
    final cur = loadAll();
    if (cur.any((e) => e.idempotencyKey == item.idempotencyKey)) return;
    cur.add(item);
    saveOfflineOutbox(cur);
  }

  static void remove(String idempotencyKey) {
    final next = loadAll()
        .where((e) => e.idempotencyKey != idempotencyKey)
        .toList();
    saveOfflineOutbox(next);
  }

  static void recordFailure(String idempotencyKey, String error) {
    final next = loadAll().map((e) {
      if (e.idempotencyKey != idempotencyKey) return e;
      return OfflineOutboxItem(
        idempotencyKey: e.idempotencyKey,
        actionType: e.actionType,
        payload: e.payload,
        createdAtIso: e.createdAtIso,
        retryCount: e.retryCount + 1,
        lastError: error,
      );
    }).toList();
    saveOfflineOutbox(next);
  }

  static int get pendingCount => loadAll().length;

  static void clear() => clearOfflineOutbox();
}
