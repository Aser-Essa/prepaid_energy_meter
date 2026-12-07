import 'package:intl/intl.dart';

abstract final class Formatters {
  static String voltage(double v) => v.toStringAsFixed(1);

  /// Formats current in mA when < 1.0 A (matching the ESP32 LCD and Blynk display) or A when >= 1.0 A.
  static ({String value, String unit}) currentParts(double amps) {
    if (amps > 0 && amps < 1.0) {
      return (value: (amps * 1000).toStringAsFixed(0), unit: 'mA');
    }
    return (value: amps.toStringAsFixed(2), unit: 'A');
  }

  static String power(double watts) {
    if (watts >= 1000) {
      return watts.toStringAsFixed(0);
    }
    return watts.toStringAsFixed(2);
  }

  static String powerFactor(double pf) => pf.clamp(0.0, 1.0).toStringAsFixed(2);

  static String energyKwh(double kwh) => kwh.toStringAsFixed(4);

  static String currency(double amount) => amount.toStringAsFixed(2);

  static String relativeTime(DateTime? dt, {DateTime? now}) {
    if (dt == null) return 'Never';
    final current = now ?? DateTime.now();
    final diff = current.difference(dt);
    if (diff.inSeconds < 5) return 'Just now';
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return DateFormat('MMM d, HH:mm').format(dt);
  }

  static String dateTime(DateTime dt) =>
      DateFormat('MMM d, yyyy · HH:mm:ss').format(dt);

  static String shortTime(DateTime dt) => DateFormat('HH:mm:ss').format(dt);

  static String shortHourMin(DateTime dt) => DateFormat('HH:mm').format(dt);

  static String shortDay(DateTime dt) => DateFormat('EEE d').format(dt);
}
