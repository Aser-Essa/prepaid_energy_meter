import 'dart:math' as math;

import '../../core/constants/meter_constants.dart';
import '../models/analytics_summary.dart';

/// Pure calculation service converting raw persisted cumulative meter telemetry
/// into interval consumption, daily aggregates, and instantaneous power curves.
abstract final class AnalyticsCalculator {
  static AnalyticsSummary compute({
    required List<TelemetrySample> allSamples30d,
    required AnalyticsTimeRange range,
    DateTime? now,
  }) {
    if (allSamples30d.isEmpty) {
      return AnalyticsSummary.empty(range);
    }

    final sorted = List<TelemetrySample>.from(allSamples30d)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final currentNow = now ?? DateTime.now();
    final windowStart = currentNow.subtract(range.duration);
    final windowSamples = sorted
        .where((s) => !s.timestamp.isBefore(windowStart))
        .toList(growable: false);

    final latest = sorted.last;
    final pricePerKwh = latest.pricePerKwh > 0
        ? latest.pricePerKwh
        : MeterConstants.firmwarePricePerKwh;

    final dailyMap = <DateTime, double>{};

    for (var i = 1; i < sorted.length; i++) {
      final prev = sorted[i - 1];
      final curr = sorted[i];
      // Positive delta guard handles ESP32 counter resets or NVS wipes
      final rawDelta = curr.energyKwh - prev.energyKwh;
      final deltaKwh = rawDelta > 0 ? rawDelta : 0.0;

      final dayKey = DateTime(
        curr.timestamp.year,
        curr.timestamp.month,
        curr.timestamp.day,
      );
      dailyMap[dayKey] = (dailyMap[dayKey] ?? 0.0) + deltaKwh;
    }

    final lastDay = DateTime(
      latest.timestamp.year,
      latest.timestamp.month,
      latest.timestamp.day,
    );
    dailyMap.putIfAbsent(lastDay, () => 0.0);

    final dailyBars =
        dailyMap.entries
            .map(
              (e) => DailyConsumptionBar(
                day: e.key,
                consumedKwh: e.value,
                estimatedCost: e.value * pricePerKwh,
              ),
            )
            .toList()
          ..sort((a, b) => a.day.compareTo(b.day));

    final todayKey = DateTime(
      currentNow.year,
      currentNow.month,
      currentNow.day,
    );
    final weekCutoff = todayKey.subtract(const Duration(days: 6));
    final monthCutoff = todayKey.subtract(const Duration(days: 29));

    double todayKwh = 0.0;
    double weeklyKwh = 0.0;
    double monthlyKwh = 0.0;
    DailyConsumptionBar? highestBar;

    for (final bar in dailyBars) {
      if (bar.day == todayKey) todayKwh = bar.consumedKwh;
      if (!bar.day.isBefore(weekCutoff)) weeklyKwh += bar.consumedKwh;
      if (!bar.day.isBefore(monthCutoff)) monthlyKwh += bar.consumedKwh;
      if (highestBar == null || bar.consumedKwh > highestBar.consumedKwh) {
        highestBar = bar;
      }
    }

    final rawSeries = <ConsumptionPoint>[];
    double windowConsumedKwh = 0.0;
    double peakPower = 0.0;
    double powerSum = 0.0;

    for (var i = 0; i < windowSamples.length; i++) {
      final curr = windowSamples[i];
      double delta = 0.0;
      if (i > 0) {
        final d = curr.energyKwh - windowSamples[i - 1].energyKwh;
        delta = d > 0 ? d : 0.0;
      }
      windowConsumedKwh += delta;
      peakPower = math.max(peakPower, curr.power);
      powerSum += curr.power;

      rawSeries.add(
        ConsumptionPoint(
          timestamp: curr.timestamp,
          intervalKwh: windowConsumedKwh,
          cumulativeKwh: curr.energyKwh,
          powerW: curr.power,
        ),
      );
    }

    final seriesPoints = _downsamplePoints(rawSeries, maxPoints: 90);
    final averagePower = windowSamples.isNotEmpty
        ? powerSum / windowSamples.length
        : 0.0;

    return AnalyticsSummary(
      range: range,
      seriesPoints: seriesPoints,
      dailyBars: dailyBars,
      totalMeterEnergyKwh: latest.energyKwh,
      windowConsumedKwh: windowConsumedKwh,
      todayConsumedKwh: todayKwh,
      weeklyConsumedKwh: weeklyKwh,
      monthlyConsumedKwh: monthlyKwh,
      highestDailyBar: highestBar,
      peakPowerW: peakPower,
      averagePowerW: averagePower,
      estimatedWindowCostEgp: windowConsumedKwh * pricePerKwh,
      pricePerKwh: pricePerKwh,
      sampleCount: windowSamples.length,
      earliestReadingAt: sorted.first.timestamp,
      latestReadingAt: latest.timestamp,
    );
  }

  static List<ConsumptionPoint> _downsamplePoints(
    List<ConsumptionPoint> points, {
    required int maxPoints,
  }) {
    if (points.length <= maxPoints) return points;
    final step = points.length / maxPoints;
    final result = <ConsumptionPoint>[];
    for (var i = 0; i < maxPoints - 1; i++) {
      result.add(points[(i * step).floor()]);
    }
    result.add(points.last);
    return result;
  }
}
