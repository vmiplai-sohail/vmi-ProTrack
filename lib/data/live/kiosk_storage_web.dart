import 'dart:convert';
import 'package:web/web.dart' as web;

class KioskCredentials {
  const KioskCredentials({
    required this.deviceId,
    required this.deviceCode,
    required this.deviceName,
    required this.businessUnitId,
    required this.deviceSecret,
  });

  final String deviceId;
  final String deviceCode;
  final String deviceName;
  final String businessUnitId;
  final String deviceSecret;
}

const _storageKey = 'vmipl_dev_kiosk_creds_v1';

KioskCredentials? loadKioskCredentials() {
  try {
    final raw = web.window.localStorage.getItem(_storageKey);
    if (raw == null || raw.isEmpty) return null;
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return KioskCredentials(
      deviceId: map['device_id'] as String,
      deviceCode: map['device_code'] as String,
      deviceName: map['device_name'] as String,
      businessUnitId: map['business_unit_id'] as String,
      deviceSecret: map['device_secret'] as String,
    );
  } catch (_) {
    return null;
  }
}

void saveKioskCredentials(KioskCredentials creds) {
  web.window.localStorage.setItem(
    _storageKey,
    jsonEncode({
      'device_id': creds.deviceId,
      'device_code': creds.deviceCode,
      'device_name': creds.deviceName,
      'business_unit_id': creds.businessUnitId,
      'device_secret': creds.deviceSecret,
    }),
  );
}

void clearKioskCredentials() {
  web.window.localStorage.removeItem(_storageKey);
}
