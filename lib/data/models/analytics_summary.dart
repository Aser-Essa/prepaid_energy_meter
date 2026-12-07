import 'package:flutter/foundation.dart';

enum AnalyticsTimeRange {
  live,
  m15,
  m30,
  h1,
  h6,
  h24,
  d7,
  d30;

  String get label {
    switch (this) {
      case AnalyticsTimeRange.live:
        return 'Live';
      case AnalyticsTimeRange.m15:
        return '15m';
      case AnalyticsTimeRange.m30:
        return '30m';
      case AnalyticsTimeRange.h1:
        return '1h';
      case AnalyticsTimeRange.h6:
        return '6h';
      case AnalyticsTimeRange.h24:
        return '24h';
      case AnalyticsTimeRange.d7:
        return '7d';
      case AnalyticsTimeRange.d30:
        return '30d';
    }
  }

  Duration get duration {
    switch (this) {
      case AnalyticsTimeRange.live:
        return const Duration(minutes: 5);
      case AnalyticsTimeRange.m15:
        return const Duration(minutes: 15);
      case AnalyticsTimeRange.m30:
        return const Duration(minutes: 30);
      case AnalyticsTimeRange.h1:
        return const Duration(hours: 1);
      case AnalyticsTimeRange.h6:
        return const Duration(hours: 6);
      case AnalyticsTimeRange.h24:
        return const Duration(hours: 24);
      case AnalyticsTimeRange.d7:
        return const Duration(days: 7);
      case AnalyticsTimeRange.d30:
        return const Duration(days: 30);
    }
  }
}

@immutable
class TelemetrySample {
  const TelemetrySample({
    required this.timestamp,
    required this.voltage,
    required this.current,
    required this.power,
    required this.powerFactor,
    required this.energyKwh,
    required this.balance,
    required this.pricePerKwh,
  });

  final DateTime timestamp;
  final double voltage;
  final double current;
  final double power;
  final double powerFactor;
  final double energyKwh;
  final double balance;
  final double pricePerKwh;

  factory TelemetrySample.fromDbMap(Map<String, dynamic> map) {
    return TelemetrySample(
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        map['timestamp_ms'] as int,
      ),
      voltage: (map['voltage'] as num).toDouble(),
      current: (map['current'] as num).toDouble(),
      power: (map['power'] as num).toDouble(),
      powerFactor: (map['power_factor'] as num).toDouble(),
      energyKwh: (map['energy_kwh'] as num).toDouble(),
      balance: (map['balance'] as num).toDouble(),
      pricePerKwh: (map['price_per_kwh'] as num).toDouble(),
    );
  }
}

@immutable
class ConsumptionPoint {
  const ConsumptionPoint({
    required this.timestamp,
    required this.intervalKwh,
    required this.cumulativeKwh,
    required this.powerW,
  });

  final DateTime timestamp;
  final double intervalKwh;
  final double cumulativeKwh;
  final double powerW;
}

@immutable
class DailyConsumptionBar {
  const DailyConsumptionBar({
    required this.day,
    required this.consumedKwh,
    required this.estimatedCost,
  });

  final DateTime day;
  final double consumedKwh;
  final double estimatedCost;
}

@immutable
class AnalyticsSummary {
  const AnalyticsSummary({
    required this.range,
    required this.seriesPoints,
    required this.dailyBars,
    required this.totalMeterEnergyKwh,
    required this.windowConsumedKwh,
    required this.todayConsumedKwh,
    required this.weeklyConsumedKwh,
    required this.monthlyConsumedKwh,
    required this.highestDailyBar,
    required this.peakPowerW,
    required this.averagePowerW,
    required this.estimatedWindowCostEgp,
    required this.pricePerKwh,
    required this.sampleCount,
    this.earliestReadingAt,
    this.latestReadingAt,
  });

  const AnalyticsSummary.empty(this.range)
    : seriesPoints = const [],
      dailyBars = const [],
      totalMeterEnergyKwh = 0,
      windowConsumedKwh = 0,
      todayConsumedKwh = 0,
      weeklyConsumedKwh = 0,
      monthlyConsumedKwh = 0,
      highestDailyBar = null,
      peakPowerW = 0,
      averagePowerW = 0,
      estimatedWindowCostEgp = 0,
      pricePerKwh = 12500.0,
      sampleCount = 0,
      earliestReadingAt = null,
      latestReadingAt = null;

  final AnalyticsTimeRange range;
  final List<ConsumptionPoint> seriesPoints;
  final List<DailyConsumptionBar> dailyBars;

  final double totalMeterEnergyKwh;
  final double windowConsumedKwh;
  final double todayConsumedKwh;
  final double weeklyConsumedKwh;
  final double monthlyConsumedKwh;
  final DailyConsumptionBar? highestDailyBar;
  final double peakPowerW;
  final double averagePowerW;
  final double estimatedWindowCostEgp;
  final double pricePerKwh;
  final int sampleCount;
  final DateTime? earliestReadingAt;
  final DateTime? latestReadingAt;

  bool get hasSeriesData => seriesPoints.length >= 2;
  bool get hasPowerData => seriesPoints.isNotEmpty;
  bool get hasDailyData => dailyBars.isNotEmpty;
}
