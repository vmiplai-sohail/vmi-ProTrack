import 'dart:convert';

import 'package:web/web.dart' as web;

import 'offline_outbox.dart';

const _kOutboxKey = 'vmi_protrack_offline_outbox_v1';

List<OfflineOutboxItem> loadOfflineOutbox() {
  try {
    final raw = web.window.localStorage.getItem(_kOutboxKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    return list
        .whereType<Map>()
        .map((m) => OfflineOutboxItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  } catch (_) {
    return [];
  }
}

void saveOfflineOutbox(List<OfflineOutboxItem> items) {
  try {
    web.window.localStorage.setItem(
      _kOutboxKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  } catch (_) {}
}

void clearOfflineOutbox() {
  try {
    web.window.localStorage.removeItem(_kOutboxKey);
  } catch (_) {}
}
