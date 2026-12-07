import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/analytics_summary.dart';
import '../models/meter_telemetry.dart';

/// Persistence contract for collected telemetry history used by Analytics charts.
abstract class MeterLocalStore {
  Future<void> init();
  Future<void> insertTelemetry(MeterTelemetry telemetry);
  Future<List<TelemetrySample>> getTelemetrySamples(
    String deviceId, {
    DateTime? since,
  });
  Future<MeterTelemetry?> getLatestTelemetry(String deviceId);
  Future<DateTime?> getEarliestTelemetryTime(String deviceId);
  Future<void> clearHistory(String deviceId);
}

class SqliteMeterLocalStore implements MeterLocalStore {
  SqliteMeterLocalStore({this.databasePathOverride});

  final String? databasePathOverride;
  Database? _db;
  DateTime? _lastSavedTelemetryAt;

  static const int _dbVersion = 1;
  static const String _dbName = 'smart_energy_meter.db';

  @override
  Future<void> init() async {
    if (_db != null) return;

    final String path;
    if (databasePathOverride != null) {
      path = databasePathOverride!;
    } else {
      final dbDir = await getDatabasesPath();
      path = p.join(dbDir, _dbName);
    }

    _db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE telemetry_readings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            device_id TEXT NOT NULL,
            timestamp_ms INTEGER NOT NULL,
            voltage REAL NOT NULL,
            current REAL NOT NULL,
            power REAL NOT NULL,
            power_factor REAL NOT NULL,
            energy_kwh REAL NOT NULL,
            balance REAL NOT NULL,
            price_per_kwh REAL NOT NULL,
            manual_off INTEGER NOT NULL,
            relay_state INTEGER NOT NULL,
            supply_status TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE INDEX idx_telemetry_device_time
          ON telemetry_readings(device_id, timestamp_ms)
        ''');
      },
    );
  }

  Database get _requireDb {
    final db = _db;
    if (db == null) {
      throw StateError('SqliteMeterLocalStore must be initialized before use.');
    }
    return db;
  }

  @override
  Future<void> insertTelemetry(MeterTelemetry telemetry) async {
    await init();
    final now = telemetry.timestamp;

    // Throttle writes to max ~1 sample per 1.5s
    if (_lastSavedTelemetryAt != null &&
        now.difference(_lastSavedTelemetryAt!).inMilliseconds < 1500) {
      return;
    }
    _lastSavedTelemetryAt = now;

    await _requireDb.insert('telemetry_readings', telemetry.toDbMap());

    // Enforce 31-day local retention window
    final cutoffMs = DateTime.now()
        .subtract(const Duration(days: 31))
        .millisecondsSinceEpoch;
    await _requireDb.delete(
      'telemetry_readings',
      where: 'timestamp_ms < ?',
      whereArgs: [cutoffMs],
    );
  }

  @override
  Future<List<TelemetrySample>> getTelemetrySamples(
    String deviceId, {
    DateTime? since,
  }) async {
    await init();
    final rows = await _requireDb.query(
      'telemetry_readings',
      where: since != null
          ? 'device_id = ? AND timestamp_ms >= ?'
          : 'device_id = ?',
      whereArgs: since != null
          ? [deviceId, since.millisecondsSinceEpoch]
          : [deviceId],
      orderBy: 'timestamp_ms ASC',
    );
    return rows.map(TelemetrySample.fromDbMap).toList(growable: false);
  }

  @override
  Future<MeterTelemetry?> getLatestTelemetry(String deviceId) async {
    await init();
    final rows = await _requireDb.query(
      'telemetry_readings',
      where: 'device_id = ?',
      whereArgs: [deviceId],
      orderBy: 'timestamp_ms DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    final ts = DateTime.fromMillisecondsSinceEpoch(r['timestamp_ms'] as int);
    return MeterTelemetry.fromJson({
      'device_id': r['device_id'],
      'voltage': r['voltage'],
      'current': r['current'],
      'power': r['power'],
      'power_factor': r['power_factor'],
      'energy_kwh': r['energy_kwh'],
      'balance': r['balance'],
      'price_per_kwh': r['price_per_kwh'],
      'manual_off': (r['manual_off'] as int) == 1,
      'relay_state': (r['relay_state'] as int) == 1,
      'supply_status': r['supply_status'],
    }, receivedAt: ts);
  }

  @override
  Future<DateTime?> getEarliestTelemetryTime(String deviceId) async {
    await init();
    final rows = await _requireDb.query(
      'telemetry_readings',
      columns: ['timestamp_ms'],
      where: 'device_id = ?',
      whereArgs: [deviceId],
      orderBy: 'timestamp_ms ASC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      rows.first['timestamp_ms'] as int,
    );
  }

  @override
  Future<void> clearHistory(String deviceId) async {
    await init();
    await _requireDb.delete(
      'telemetry_readings',
      where: 'device_id = ?',
      whereArgs: [deviceId],
    );
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

/// Fallback store for Web platform or pure in-memory widget tests.
class InMemoryMeterLocalStore implements MeterLocalStore {
  final List<MeterTelemetry> _telemetry = [];

  @override
  Future<void> init() async {}

  @override
  Future<void> insertTelemetry(MeterTelemetry telemetry) async {
    _telemetry.add(telemetry);
    if (_telemetry.length > 5000) {
      _telemetry.removeRange(0, _telemetry.length - 5000);
    }
  }

  @override
  Future<List<TelemetrySample>> getTelemetrySamples(
    String deviceId, {
    DateTime? since,
  }) async {
    return _telemetry
        .where(
          (t) =>
              t.deviceId == deviceId &&
              (since == null || !t.timestamp.isBefore(since)),
        )
        .map(
          (t) => TelemetrySample(
            timestamp: t.timestamp,
            voltage: t.voltage,
            current: t.current,
            power: t.power,
            powerFactor: t.powerFactor,
            energyKwh: t.energyKwh,
            balance: t.balance,
            pricePerKwh: t.pricePerKwh,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<MeterTelemetry?> getLatestTelemetry(String deviceId) async {
    final matching = _telemetry.where((t) => t.deviceId == deviceId);
    return matching.isEmpty ? null : matching.last;
  }

  @override
  Future<DateTime?> getEarliestTelemetryTime(String deviceId) async {
    final matching = _telemetry.where((t) => t.deviceId == deviceId);
    return matching.isEmpty ? null : matching.first.timestamp;
  }

  @override
  Future<void> clearHistory(String deviceId) async {
    _telemetry.removeWhere((t) => t.deviceId == deviceId);
  }
}

MeterLocalStore createPlatformLocalStore() {
  if (kIsWeb) {
    return InMemoryMeterLocalStore();
  }
  return SqliteMeterLocalStore();
}
