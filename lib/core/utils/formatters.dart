import 'package:intl/intl.dart';

/// Deterministic formatting utilities for INR, Indian numbering, DD/MM/YYYY,
/// 12-hour AM/PM and Asia/Kolkata (IST, UTC+05:30).
class AppFormatters {
  const AppFormatters._();

  static final NumberFormat _inrFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  static final NumberFormat _inrWholeFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  static final NumberFormat _intFormat = NumberFormat('#,##,##0', 'en_IN');

  /// Format integer paise as Indian Rupees (e.g., 225050 -> ₹2,250.50).
  static String inrFromPaise(int paise, {bool trimZeroDecimals = false}) {
    if (trimZeroDecimals && paise % 100 == 0) {
      return _inrWholeFormat.format(paise ~/ 100);
    }
    return _inrFormat.format(paise / 100.0);
  }

  /// Format whole count using Indian digit grouping (e.g., 1,24,500).
  static String quantity(int value) => _intFormat.format(value);

  /// Format basis points (100 bps = 1%) as percentage string.
  static String percentageFromBps(int bps) {
    final whole = bps ~/ 100;
    final frac = bps.abs() % 100;
    if (frac == 0) return '$whole%';
    return '$whole.${frac.toString().padLeft(2, '0')}%';
  }

  /// Convert any UTC/local DateTime to IST wall-clock DateTime fields.
  static DateTime toIstWallClock(DateTime dt) {
    final utc = dt.toUtc();
    return utc.add(const Duration(hours: 5, minutes: 30));
  }

  /// Format DD/MM/YYYY in Asia/Kolkata time.
  static String dateIst(DateTime dt) {
    final ist = toIstWallClock(dt);
    final d = ist.day.toString().padLeft(2, '0');
    final m = ist.month.toString().padLeft(2, '0');
    final y = ist.year.toString();
    return '$d/$m/$y';
  }

  /// Format 12-hour AM/PM time in Asia/Kolkata time.
  static String timeIst(DateTime dt) {
    final ist = toIstWallClock(dt);
    final hour24 = ist.hour;
    final period = hour24 >= 12 ? 'PM' : 'AM';
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    final h = hour12.toString().padLeft(2, '0');
    final min = ist.minute.toString().padLeft(2, '0');
    return '$h:$min $period';
  }

  /// Format DD/MM/YYYY • hh:mm AM/PM in Asia/Kolkata time.
  static String dateTimeIst(DateTime dt) => '${dateIst(dt)} • ${timeIst(dt)}';
}
