import 'package:flutter/foundation.dart';

import '../../core/constants/meter_constants.dart';
import 'supply_status.dart';

/// Defensive numeric parsing helper for MQTT JSON payloads.
double? parseFiniteDouble(dynamic raw) {
  if (raw is num) {
    final d = raw.toDouble();
    return d.isFinite ? d : null;
  }
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}

bool? parseBool(dynamic raw) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final v = raw.trim().toLowerCase();
    if (v == 'true' || v == '1') return true;
    if (v == 'false' || v == '0') return false;
  }
  return null;
}

DateTime? parseIsoTimestamp(dynamic raw) {
  if (raw is! String || raw.trim().isEmpty) return null;
  final parsed = DateTime.tryParse(raw.trim());
  if (parsed == null) return null;
  // Reject un-synced 1970 epoch dates
  if (parsed.year < 2020) return null;
  return parsed.toLocal();
}

@immutable
class MeterTelemetry {
  const MeterTelemetry({
    required this.deviceId,
    required this.voltage,
    required this.current,
    required this.power,
    required this.powerFactor,
    required this.energyKwh,
    required this.balance,
    required this.pricePerKwh,
    required this.manualOff,
    required this.relayState,
    required this.bootDelayActive,
    required this.supplyStatus,
    required this.wifiConnected,
    required this.timestamp,
    required this.receivedAt,
    this.wifiRssi,
    this.uptimeMs,
  });

  final String deviceId;
  final double voltage;
  final double current;
  final double power;
  final double powerFactor;
  final double energyKwh;
  final double balance;
  final double pricePerKwh;
  final bool manualOff;
  final bool relayState;
  final bool bootDelayActive;
  final SupplyStatus supplyStatus;
  final bool wifiConnected;
  final int? wifiRssi;
  final int? uptimeMs;
  final DateTime timestamp;
  final DateTime receivedAt;

  bool get isLowBalance =>
      balance > 0 && balance <= MeterConstants.lowBalanceThreshold;
  bool get isDepleted => balance <= 0.0;
  double get estimatedTotalCost => energyKwh * pricePerKwh;

  /// Parses an incoming telemetry JSON object safely.
  /// Throws [FormatException] if required fields are missing or invalid.
  factory MeterTelemetry.fromJson(
    Map<String, dynamic> json, {
    String fallbackDeviceId = MeterConstants.defaultDeviceId,
    DateTime? receivedAt,
  }) {
    final now = receivedAt ?? DateTime.now();

    final voltage = parseFiniteDouble(json['voltage']);
    final current = parseFiniteDouble(json['current']);
    final power = parseFiniteDouble(json['power']);
    final energyKwh = parseFiniteDouble(json['energy_kwh']);
    final balance = parseFiniteDouble(json['balance']);

    if (voltage == null ||
        current == null ||
        power == null ||
        energyKwh == null ||
        balance == null) {
      throw const FormatException(
        'Telemetry payload missing required fields (voltage, current, power, energy_kwh, balance)',
      );
    }

    if (voltage < 0 || current < 0 || power < 0 || energyKwh < 0) {
      throw const FormatException(
        'Telemetry payload contains negative electrical measurements',
      );
    }

    final pfRaw = parseFiniteDouble(json['power_factor']) ?? 0.0;
    final pf = pfRaw.clamp(0.0, 1.0);
    final pricePerKwh =
        parseFiniteDouble(json['price_per_kwh']) ??
        MeterConstants.firmwarePricePerKwh;
    final manualOff = parseBool(json['manual_off']) ?? false;
    final relayState = parseBool(json['relay_state']) ?? false;
    final bootDelay = parseBool(json['boot_delay_active']) ?? false;
    final wifiConnected = parseBool(json['wifi_connected']) ?? true;
    final wifiRssi = (json['wifi_rssi'] is num)
        ? (json['wifi_rssi'] as num).toInt()
        : null;
    final uptimeMs = (json['uptime_ms'] is num)
        ? (json['uptime_ms'] as num).toInt()
        : null;

    final deviceId =
        (json['device_id'] is String &&
            (json['device_id'] as String).trim().isNotEmpty)
        ? (json['device_id'] as String).trim()
        : fallbackDeviceId;

    final timestamp = parseIsoTimestamp(json['timestamp']) ?? now;
    final supplyStatus = SupplyStatus.fromWire(
      json['supply_status'] as String?,
      manualOff: manualOff,
      balance: balance,
      relayState: relayState,
      bootDelay: bootDelay,
    );

    return MeterTelemetry(
      deviceId: deviceId,
      voltage: voltage,
      current: current,
      power: power,
      powerFactor: pf,
      energyKwh: energyKwh,
      balance: balance < 0 ? 0.0 : balance,
      pricePerKwh: pricePerKwh > 0
          ? pricePerKwh
          : MeterConstants.firmwarePricePerKwh,
      manualOff: manualOff,
      relayState: relayState,
      bootDelayActive: bootDelay,
      supplyStatus: supplyStatus,
      wifiConnected: wifiConnected,
      wifiRssi: wifiRssi,
      uptimeMs: uptimeMs,
      timestamp: timestamp,
      receivedAt: now,
    );
  }

  Map<String, dynamic> toDbMap() {
    return {
      'device_id': deviceId,
      'timestamp_ms': timestamp.millisecondsSinceEpoch,
      'voltage': voltage,
      'current': current,
      'power': power,
      'power_factor': powerFactor,
      'energy_kwh': energyKwh,
      'balance': balance,
      'price_per_kwh': pricePerKwh,
      'manual_off': manualOff ? 1 : 0,
      'relay_state': relayState ? 1 : 0,
      'supply_status': supplyStatus.name,
    };
  }
}
