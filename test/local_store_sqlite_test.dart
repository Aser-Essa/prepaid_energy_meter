import 'package:flutter_test/flutter_test.dart';
import 'package:smart_energy_meter/data/local/app_database.dart';
import 'package:smart_energy_meter/data/models/meter_telemetry.dart';
import 'package:smart_energy_meter/data/models/supply_status.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('persists and queries telemetry samples for analytics', () async {
    final store = SqliteMeterLocalStore(
      databasePathOverride: inMemoryDatabasePath,
    );
    await store.init();
    addTearDown(store.close);

    final t = DateTime(2026, 12, 6, 16, 0);
    await store.insertTelemetry(
      MeterTelemetry(
        deviceId: 'esp32-meter-01',
        voltage: 231.4,
        current: 0.5,
        power: 110.2,
        powerFactor: 0.95,
        energyKwh: 1.25,
        balance: 9.75,
        pricePerKwh: 12500.0,
        manualOff: false,
        relayState: true,
        bootDelayActive: false,
        supplyStatus: SupplyStatus.on,
        wifiConnected: true,
        timestamp: t,
        receivedAt: t,
      ),
    );

    final samples = await store.getTelemetrySamples('esp32-meter-01');
    expect(samples.length, 1);
    expect(samples.first.voltage, 231.4);

    final latest = await store.getLatestTelemetry('esp32-meter-01');
    expect(latest?.balance, 9.75);

    await store.clearHistory('esp32-meter-01');
    expect(await store.getTelemetrySamples('esp32-meter-01'), isEmpty);
  });
}
