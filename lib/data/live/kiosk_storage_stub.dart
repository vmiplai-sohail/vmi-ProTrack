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

KioskCredentials? _mem;

KioskCredentials? loadKioskCredentials() => _mem;

void saveKioskCredentials(KioskCredentials creds) {
  _mem = creds;
}

void clearKioskCredentials() {
  _mem = null;
}
