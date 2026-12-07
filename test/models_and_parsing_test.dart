import 'package:flutter_test/flutter_test.dart';
import 'package:smart_energy_meter/core/utils/formatters.dart';
import 'package:smart_energy_meter/data/models/analytics_summary.dart';
import 'package:smart_energy_meter/data/models/meter_command.dart';
import 'package:smart_energy_meter/data/models/meter_status.dart';
import 'package:smart_energy_meter/data/models/meter_telemetry.dart';
import 'package:smart_energy_meter/data/models/supply_status.dart';
import 'package:smart_energy_meter/data/repositories/analytics_calculator.dart';

void main() {
  group('MeterTelemetry JSON parsing', () {
    test('parses valid ESP32 telemetry payload accurately', () {
      final t = MeterTelemetry.fromJson({
        'device_id': 'esp32-meter-01',
        'message_type': 'telemetry',
        'timestamp': '2026-12-06T15:10:00Z',
        'uptime_ms': 124500,
        'voltage': 249.32,
        'current': 0.04,
        'power': 5.38,
        'power_factor': 0.53,
        'energy_kwh': 0.1254,
        'balance': 4.75,
        'price_per_kwh': 12500.0,
        'manual_off': false,
        'relay_state': true,
        'boot_delay_active': false,
        'supply_status': 'on',
        'wifi_connected': true,
        'wifi_rssi': -58,
      });

      expect(t.deviceId, 'esp32-meter-01');
      expect(t.voltage, 249.32);
      expect(t.current, 0.04);
      expect(t.power, 5.38);
      expect(t.powerFactor, 0.53);
      expect(t.energyKwh, 0.1254);
      expect(t.balance, 4.75);
      expect(t.pricePerKwh, 12500.0);
      expect(t.manualOff, false);
      expect(t.relayState, true);
      expect(t.supplyStatus, SupplyStatus.on);
    });

    test('rejects missing required fields and negative measurements', () {
      expect(
        () => MeterTelemetry.fromJson({'voltage': 220.0}),
        throwsFormatException,
      );

      expect(
        () => MeterTelemetry.fromJson({
          'voltage': -10.0,
          'current': 0.5,
          'power': 100.0,
          'energy_kwh': 1.0,
          'balance': 5.0,
        }),
        throwsFormatException,
      );

      expect(
        () => MeterTelemetry.fromJson({
          'voltage': 'not-a-number',
          'current': 0.5,
          'power': 100.0,
          'energy_kwh': 1.0,
          'balance': 5.0,
        }),
        throwsFormatException,
      );
    });
  });

  group('MeterStatus & CommandResponse parsing', () {
    test('parses LWT offline status cleanly', () {
      final s = MeterStatus.fromJson({
        'device_id': 'esp32-meter-01',
        'message_type': 'status',
        'online': false,
        'supply_status': 'offline',
      });

      expect(s.online, false);
      expect(s.relayState, false);
      expect(s.supplyStatus, SupplyStatus.offline);
    });

    test('parses CommandResponse with previous and updated balance', () {
      final r = CommandResponse.fromJson({
        'device_id': 'esp32-meter-01',
        'request_id': 'req-123',
        'command': 'add_credit',
        'status': 'success',
        'code': 'OK',
        'message': 'Added 5.00 EGP',
        'previous_balance': 4.75,
        'balance': 9.75,
        'manual_off': false,
        'relay_state': true,
        'supply_status': 'on',
        'duplicate': false,
      });

      expect(r.isSuccess, true);
      expect(r.previousBalance, 4.75);
      expect(r.balance, 9.75);
      expect(r.relayState, true);
    });
  });

  group('AnalyticsCalculator', () {
    test('returns empty summary when no samples exist', () {
      final summary = AnalyticsCalculator.compute(
        allSamples30d: const [],
        range: AnalyticsTimeRange.h1,
      );

      expect(summary.sampleCount, 0);
      expect(summary.hasSeriesData, false);
      expect(summary.hasDailyData, false);
    });

    test('handles cumulative energy deltas and counter resets without negative consumption', () {
      final now = DateTime(2026, 12, 6, 14, 0);
      final samples = [
        TelemetrySample(
          timestamp: now.subtract(const Duration(minutes: 40)),
          voltage: 230,
          current: 1.0,
          power: 230,
          powerFactor: 1.0,
          energyKwh: 1.000,
          balance: 10.0,
          pricePerKwh: 12500.0,
        ),
        TelemetrySample(
          timestamp: now.subtract(const Duration(minutes: 20)),
          voltage: 230,
          current: 2.0,
          power: 460,
          powerFactor: 1.0,
          energyKwh: 1.100,
          balance: 9.0,
          pricePerKwh: 12500.0,
        ),
        TelemetrySample(
          timestamp: now.subtract(const Duration(minutes: 10)),
          voltage: 230,
          current: 1.5,
          power: 345,
          powerFactor: 1.0,
          energyKwh: 0.020,
          balance: 9.0,
          pricePerKwh: 12500.0,
        ),
        TelemetrySample(
          timestamp: now.subtract(const Duration(minutes: 2)),
          voltage: 230,
          current: 1.5,
          power: 345,
          powerFactor: 1.0,
          energyKwh: 0.070,
          balance: 8.5,
          pricePerKwh: 12500.0,
        ),
      ];

      final summary = AnalyticsCalculator.compute(
        allSamples30d: samples,
        range: AnalyticsTimeRange.h1,
        now: now,
      );

      expect(summary.windowConsumedKwh, closeTo(0.150, 1e-6));
      expect(summary.peakPowerW, 460);
      expect(summary.averagePowerW, closeTo((230 + 460 + 345 + 345) / 4, 1e-6));
      expect(summary.hasSeriesData, true);
      expect(summary.seriesPoints.every((p) => p.intervalKwh >= 0), true);
    });
  });

  group('Formatters', () {
    test('formats energy kWh with 4 decimal places', () {
      expect(Formatters.energyKwh(0.1254), '0.1254');
      expect(Formatters.energyKwh(1.25), '1.2500');
      expect(Formatters.energyKwh(0), '0.0000');
    });
  });
}
