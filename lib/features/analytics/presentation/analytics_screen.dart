import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/analytics_summary.dart';
import '../../../data/repositories/meter_repository.dart';
import '../../../shared/widgets/empty_state_card.dart';

class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  int? _selectedBarIndex;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(meterControllerProvider);
    final summary = state.analytics;
    final selectedRange = state.selectedRange;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        _AnalyticsHeader(
          totalKwh: state.currentEnergyKwh ?? summary.totalMeterEnergyKwh,
          selectedRange: selectedRange,
          onRangeChanged: (range) {
            setState(() => _selectedBarIndex = null);
            ref.read(meterControllerProvider.notifier).setAnalyticsRange(range);
          },
        ),
        const SizedBox(height: 16),
        _StatisticsGrid(summary: summary),
        const SizedBox(height: 16),
        _EnergyLineChartCard(summary: summary),
        const SizedBox(height: 16),
        _DailyBarChartCard(
          summary: summary,
          selectedIndex: _selectedBarIndex,
          onSelectBar: (idx) => setState(() => _selectedBarIndex = idx),
        ),
        const SizedBox(height: 16),
        _PowerAreaChartCard(summary: summary),
      ],
    );
  }
}

class _AnalyticsHeader extends StatelessWidget {
  const _AnalyticsHeader({
    required this.totalKwh,
    required this.selectedRange,
    required this.onRangeChanged,
  });

  final double totalKwh;
  final AnalyticsTimeRange selectedRange;
  final ValueChanged<AnalyticsTimeRange> onRangeChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Energy Analytics',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            Text(
              '${Formatters.energyKwh(totalKwh)} kWh',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: p.accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: AnalyticsTimeRange.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, idx) {
              final range = AnalyticsTimeRange.values[idx];
              final selected = range == selectedRange;
              return ChoiceChip(
                label: Text(range.label),
                selected: selected,
                onSelected: (_) => onRangeChanged(range),
                selectedColor: p.accent,
                labelStyle: TextStyle(
                  color: selected ? p.accentContrast : p.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
                side: BorderSide(color: selected ? p.accent : p.border),
                backgroundColor: p.surface,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _StatisticsGrid extends StatelessWidget {
  const _StatisticsGrid({required this.summary});

  final AnalyticsSummary summary;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasAny = summary.sampleCount > 0;

    final items = [
      (
        'Today',
        summary.hasDailyData
            ? '${Formatters.energyKwh(summary.todayConsumedKwh)} kWh'
            : '—',
        p.accent,
      ),
      (
        '7 Days',
        summary.hasDailyData
            ? '${Formatters.energyKwh(summary.weeklyConsumedKwh)} kWh'
            : '—',
        p.power,
      ),
      (
        '30 Days',
        summary.hasDailyData
            ? '${Formatters.energyKwh(summary.monthlyConsumedKwh)} kWh'
            : '—',
        p.current,
      ),
      (
        'Peak Power',
        hasAny ? '${Formatters.power(summary.peakPowerW)} W' : '—',
        p.voltage,
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.35,
      ),
      itemBuilder: (context, index) {
        final item = items[index];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                item.$1,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: p.textSecondary),
              ),
              Text(
                item.$2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: item.$2 == '—' ? p.textSecondary : item.$3,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _EnergyLineChartCard extends StatelessWidget {
  const _EnergyLineChartCard({required this.summary});

  final AnalyticsSummary summary;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    if (!summary.hasSeriesData) {
      return EmptyStateCard(
        icon: Icons.show_chart_rounded,
        accentColor: p.accent,
        title: 'Energy Consumption (${summary.range.label})',
        message: 'Needs at least two live telemetry readings in this window to plot consumed energy.',
      );
    }

    final points = summary.seriesPoints;
    final spots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].intervalKwh),
    ];
    final maxY = math.max(
      0.0001,
      points.map((e) => e.intervalKwh).reduce(math.max) * 1.15,
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Energy Consumption (${summary.range.label})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                '+${Formatters.energyKwh(summary.windowConsumedKwh)} kWh',
                style: TextStyle(
                  color: p.accent,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 190,
            child: LineChart(
              LineChartData(
                minY: 0,
                maxY: maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: p.border.withValues(alpha: 0.5),
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 56,
                      getTitlesWidget: (val, _) => Text(
                        val.toStringAsFixed(4),
                        style: TextStyle(fontSize: 10, color: p.textSecondary),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      interval: math.max(
                        1,
                        (points.length / 4).floorToDouble(),
                      ),
                      getTitlesWidget: (val, _) {
                        final idx = val.toInt();
                        if (idx < 0 || idx >= points.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            Formatters.shortHourMin(points[idx].timestamp),
                            style: TextStyle(
                              fontSize: 10,
                              color: p.textSecondary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => p.surfaceSecondary,
                    getTooltipItems: (touched) => touched.map((s) {
                      final pt = points[s.spotIndex];
                      return LineTooltipItem(
                        '${Formatters.energyKwh(pt.intervalKwh)} kWh\n${Formatters.shortTime(pt.timestamp)}',
                        TextStyle(
                          color: p.textPrimary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      );
                    }).toList(),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    preventCurveOverShooting: true,
                    color: p.accent,
                    barWidth: 2.5,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: true,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          p.accent.withValues(alpha: 0.28),
                          p.accent.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyBarChartCard extends StatelessWidget {
  const _DailyBarChartCard({
    required this.summary,
    required this.selectedIndex,
    required this.onSelectBar,
  });

  final AnalyticsSummary summary;
  final int? selectedIndex;
  final ValueChanged<int?> onSelectBar;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    if (!summary.hasDailyData) {
      return EmptyStateCard(
        icon: Icons.bar_chart_rounded,
        accentColor: p.power,
        title: 'Daily Consumption',
        message: 'Daily totals will appear once readings are recorded.',
      );
    }

    final bars = summary.dailyBars.length > 7
        ? summary.dailyBars.sublist(summary.dailyBars.length - 7)
        : summary.dailyBars;
    final maxBarVal = bars.map((b) => b.consumedKwh).reduce(math.max);
    final maxY = math.max(0.0004, maxBarVal * 1.25);
    final selectedBar =
        (selectedIndex != null &&
            selectedIndex! >= 0 &&
            selectedIndex! < bars.length)
        ? bars[selectedIndex!]
        : summary.highestDailyBar;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Daily Consumption',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (selectedBar != null)
                Text(
                  '${Formatters.shortDay(selectedBar.day)}: ${Formatters.energyKwh(selectedBar.consumedKwh)} kWh',
                  style: TextStyle(
                    fontSize: 12,
                    color: p.power,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 185,
            child: BarChart(
              BarChartData(
                minY: 0,
                maxY: maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: p.border.withValues(alpha: 0.5),
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                barTouchData: BarTouchData(
                  touchCallback: (event, response) {
                    if (event.isInterestedForInteractions &&
                        response?.spot != null) {
                      onSelectBar(response!.spot!.touchedBarGroupIndex);
                    }
                  },
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => p.surfaceSecondary,
                    getTooltipItem: (group, _, rod, _) {
                      final bar = bars[group.x];
                      return BarTooltipItem(
                        '${Formatters.shortDay(bar.day)}\n${Formatters.energyKwh(bar.consumedKwh)} kWh',
                        TextStyle(color: p.textPrimary, fontSize: 11),
                      );
                    },
                  ),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 56,
                      getTitlesWidget: (v, _) => Text(
                        v.toStringAsFixed(4),
                        style: TextStyle(fontSize: 10, color: p.textSecondary),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (val, _) {
                        final idx = val.toInt();
                        if (idx < 0 || idx >= bars.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            Formatters.shortDay(bars[idx].day),
                            style: TextStyle(
                              fontSize: 10,
                              color: p.textSecondary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < bars.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: bars[i].consumedKwh,
                          width: 18,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                          color:
                              selectedIndex == i ||
                                  (selectedIndex == null &&
                                      bars[i].day ==
                                          summary.highestDailyBar?.day)
                              ? p.accent
                              : p.power,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PowerAreaChartCard extends StatelessWidget {
  const _PowerAreaChartCard({required this.summary});

  final AnalyticsSummary summary;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    if (!summary.hasPowerData) {
      return EmptyStateCard(
        icon: Icons.bolt_rounded,
        accentColor: p.power,
        title: 'Power Usage (W)',
        message: 'Live wattage samples will populate this chart as telemetry arrives.',
      );
    }

    final points = summary.seriesPoints;
    final spots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].powerW),
    ];
    final maxY = math.max(10.0, summary.peakPowerW * 1.2);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Power Usage (W)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                'Avg ${Formatters.power(summary.averagePowerW)} W · Peak ${Formatters.power(summary.peakPowerW)} W',
                style: TextStyle(
                  fontSize: 11.5,
                  color: p.power,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 180,
            child: LineChart(
              LineChartData(
                minY: 0,
                maxY: maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: p.border.withValues(alpha: 0.5),
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 40,
                      getTitlesWidget: (v, _) => Text(
                        v.toStringAsFixed(0),
                        style: TextStyle(fontSize: 10, color: p.textSecondary),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      interval: math.max(
                        1,
                        (points.length / 4).floorToDouble(),
                      ),
                      getTitlesWidget: (val, _) {
                        final idx = val.toInt();
                        if (idx < 0 || idx >= points.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            Formatters.shortHourMin(points[idx].timestamp),
                            style: TextStyle(
                              fontSize: 10,
                              color: p.textSecondary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => p.surfaceSecondary,
                    getTooltipItems: (touched) => touched.map((s) {
                      final pt = points[s.spotIndex];
                      return LineTooltipItem(
                        '${Formatters.power(pt.powerW)} W\n${Formatters.shortTime(pt.timestamp)}',
                        TextStyle(
                          color: p.textPrimary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      );
                    }).toList(),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    preventCurveOverShooting: true,
                    color: p.power,
                    barWidth: 2.2,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: true,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          p.power.withValues(alpha: 0.28),
                          p.power.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
