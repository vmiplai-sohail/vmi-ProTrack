import 'offline_outbox.dart';

final List<OfflineOutboxItem> _memoryOutbox = [];

List<OfflineOutboxItem> loadOfflineOutbox() => List.of(_memoryOutbox);

void saveOfflineOutbox(List<OfflineOutboxItem> items) {
  _memoryOutbox
    ..clear()
    ..addAll(items);
}

void clearOfflineOutbox() => _memoryOutbox.clear();
