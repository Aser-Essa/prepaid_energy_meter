import 'package:flutter/foundation.dart';

import '../../core/constants/meter_constants.dart';
import 'meter_telemetry.dart';
import 'supply_status.dart';

@immutable
class MeterStatus {
  const MeterStatus({
    required this.deviceId,
    required this.online,
    required this.manualOff,
    required this.relayState,
    required this.bootDelayActive,
    required this.supplyStatus,
    required this.wifiConnected,
    required this.timestamp,
    required this.receivedAt,
    this.firmwareVersion,
    this.balance,
    this.energyKwh,
    this.pricePerKwh,
    this.wifiRssi,
    this.uptimeMs,
  });

  final String deviceId;
  final bool online;
  final String? firmwareVersion;
  final bool manualOff;
  final bool relayState;
  final bool bootDelayActive;
  final SupplyStatus supplyStatus;
  final double? balance;
  final double? energyKwh;
  final double? pricePerKwh;
  final bool wifiConnected;
  final int? wifiRssi;
  final int? uptimeMs;
  final DateTime timestamp;
  final DateTime receivedAt;

  factory MeterStatus.fromJson(
    Map<String, dynamic> json, {
    String fallbackDeviceId = MeterConstants.defaultDeviceId,
    DateTime? receivedAt,
  }) {
    final now = receivedAt ?? DateTime.now();
    if (!json.containsKey('online') && !json.containsKey('supply_status')) {
      throw const FormatException(
        'Status payload missing online/supply_status fields',
      );
    }

    final online = parseBool(json['online']) ?? false;
    final manualOff = parseBool(json['manual_off']) ?? false;
    final relayState = online
        ? (parseBool(json['relay_state']) ?? false)
        : false;
    final bootDelay = parseBool(json['boot_delay_active']) ?? false;
    final balance = parseFiniteDouble(json['balance']);
    final energyKwh = parseFiniteDouble(json['energy_kwh']);
    final pricePerKwh = parseFiniteDouble(json['price_per_kwh']);
    final wifiConnected = online && (parseBool(json['wifi_connected']) ?? true);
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
    final firmwareVersion = json['firmware_version'] as String?;
    final timestamp = parseIsoTimestamp(json['timestamp']) ?? now;

    final supplyStatus = !online
        ? SupplyStatus.offline
        : SupplyStatus.fromWire(
            json['supply_status'] as String?,
            manualOff: manualOff,
            balance: balance,
            relayState: relayState,
            bootDelay: bootDelay,
          );

    return MeterStatus(
      deviceId: deviceId,
      online: online,
      firmwareVersion: firmwareVersion,
      manualOff: manualOff,
      relayState: relayState,
      bootDelayActive: bootDelay,
      supplyStatus: supplyStatus,
      balance: balance,
      energyKwh: energyKwh,
      pricePerKwh: pricePerKwh,
      wifiConnected: wifiConnected,
      wifiRssi: wifiRssi,
      uptimeMs: uptimeMs,
      timestamp: timestamp,
      receivedAt: now,
    );
  }
}
