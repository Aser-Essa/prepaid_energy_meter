import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/meter_constants.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/meter_command.dart';
import '../../../data/models/supply_status.dart';
import '../../../data/repositories/meter_repository.dart';
import '../../../services/mqtt/mqtt_connection_state.dart';
import '../../../shared/widgets/connection_status_pill.dart';
import '../../../shared/widgets/empty_state_card.dart';
import '../../../shared/widgets/metric_card.dart';
import '../../../shared/widgets/stale_data_banner.dart';

class HomeDashboardScreen extends ConsumerWidget {
  const HomeDashboardScreen({super.key});

  Future<void> _confirmAndSendCredit(
    BuildContext context,
    WidgetRef ref,
    MeterDashboardState state,
    double amount,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Credit Addition'),
        content: Text(
          'Send a request to ${state.preferences.mqttConfig.deviceId} '
          'to add +${amount.toStringAsFixed(2)} ${MeterConstants.currency}?\n\n'
          'Balance updates only after ESP32 confirmation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final response = await ref
        .read(meterControllerProvider.notifier)
        .addCredit(amount);
    if (!context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    if (response != null && response.isSuccess) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Confirmed: ${response.message} (Balance: ${response.balance.toStringAsFixed(2)} EGP)',
          ),
        ),
      );
    } else {
      final msg =
          ref.read(meterControllerProvider).commandState.message ??
          'Credit request failed.';
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _openCustomCreditSheet(
    BuildContext context,
    WidgetRef ref,
    MeterDashboardState state,
  ) async {
    final formKey = GlobalKey<FormState>();
    final amountCtrl = TextEditingController();

    final selectedAmount = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Add Prepaid Credit',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: MeterConstants.presetCreditAmounts.map((amt) {
                    return ActionChip(
                      label: Text('+${amt.toStringAsFixed(0)} EGP'),
                      onPressed: () => Navigator.of(ctx).pop(amt),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Custom Amount (EGP)',
                          hintText: '0.01 - 1000',
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) {
                            return 'Enter an amount';
                          }
                          final parsed = double.tryParse(val.trim());
                          if (parsed == null || parsed <= 0) {
                            return 'Must be > 0 EGP';
                          }
                          if (parsed > MeterConstants.maxCreditPerRequest) {
                            return 'Max ${MeterConstants.maxCreditPerRequest.toStringAsFixed(0)} EGP';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 52,
                      child: FilledButton(
                        onPressed: () {
                          if (formKey.currentState!.validate()) {
                            Navigator.of(ctx)
                                .pop(double.parse(amountCtrl.text.trim()));
                          }
                        },
                        child: const Text('Add'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    amountCtrl.dispose();
    if (selectedAmount != null && context.mounted) {
      await _confirmAndSendCredit(context, ref, state, selectedAmount);
    }
  }

  Future<void> _confirmTogglePower(
    BuildContext context,
    WidgetRef ref,
    MeterDashboardState state,
    bool targetPowerOn,
  ) async {
    final balance = state.currentBalance;
    final warningMessage = targetPowerOn
        ? 'Request manual power ON?${(balance != null && balance <= 0) ? "\n\nNote: Because balance is 0.00 EGP, ESP32 will keep the relay OFF until credit is added." : ""}'
        : 'Switch manual power OFF? ESP32 will immediately open the relay and cut electricity supply.';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(targetPowerOn ? 'Confirm Power ON' : 'Confirm Power OFF'),
        content: Text(warningMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(targetPowerOn ? 'Switch ON' : 'Switch OFF'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final response = await ref
        .read(meterControllerProvider.notifier)
        .setManualPower(targetPowerOn);
    if (!context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    if (response != null && response.isSuccess) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Confirmed: ${response.message} (Relay: ${response.relayState ? "ON" : "OFF"})',
          ),
        ),
      );
    } else {
      final msg =
          ref.read(meterControllerProvider).commandState.message ??
          'Power command failed.';
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final state = ref.watch(meterControllerProvider);

    final telemetry = state.latestTelemetry;
    final hasTelemetry = telemetry != null;
    final balance = state.currentBalance;
    final isStale = state.isTelemetryStale || !state.isBrokerConnected;
    final cmdState = state.commandState;
    final isCreditPending =
        cmdState.isPending &&
        cmdState.commandType == MeterCommandType.addCredit;
    final isPowerPending =
        cmdState.isPending && cmdState.commandType == MeterCommandType.setPower;
    final canSendCommand = state.isBrokerConnected && !cmdState.isPending;

    return RefreshIndicator(
      onRefresh: () async {
        if (state.isBrokerConnected) {
          await ref
              .read(meterControllerProvider.notifier)
              .requestDeviceStatus();
        } else {
          await ref.read(meterControllerProvider.notifier).reconnect();
        }
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _DashboardHeader(
            deviceId: state.preferences.mqttConfig.deviceId,
            connection: state.connection,
            lastSeenAt: state.lastSeenAt,
          ),
          const SizedBox(height: 14),
          if (state.connection.status == MqttConnectionStatus.unconfigured) ...[
            EmptyStateCard(
              icon: Icons.vpn_key_outlined,
              accentColor: p.warning,
              title: 'EMQX Credentials Required',
              message: 'Configure your EMQX username and password in Settings to connect.',
              actionLabel: 'Open Settings',
              onAction: () => context.go(AppRoutes.settings),
            ),
            const SizedBox(height: 14),
          ] else
            StaleDataBanner(
              isBrokerConnected: state.isBrokerConnected,
              isDeviceOnline: state.isDeviceOnline,
              isStale: state.isTelemetryStale,
              lastSeenAt: state.lastSeenAt,
              onReconnect: () =>
                  ref.read(meterControllerProvider.notifier).reconnect(),
            ),
          _BalanceCard(
            balance: balance,
            isStale: isStale,
            isPending: isCreditPending,
            onQuickTopUp: canSendCommand
                ? () => _confirmAndSendCredit(
                    context,
                    ref,
                    state,
                    MeterConstants.quickTopUpAmount,
                  )
                : null,
            onCustomTopUp: canSendCommand
                ? () => _openCustomCreditSheet(context, ref, state)
                : null,
          ),
          const SizedBox(height: 14),
          _PowerControlCard(
            title: 'Power & Relay Control',
            manualOff: state.manualOff,
            relayState: state.actualRelayState,
            supplyStatus: state.effectiveSupplyStatus,
            canControl: canSendCommand,
            isPending: isPowerPending,
            onPowerOn: () => _confirmTogglePower(context, ref, state, true),
            onPowerOff: () => _confirmTogglePower(context, ref, state, false),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Live Measurements',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (hasTelemetry)
                Text(
                  isStale ? 'Cached' : 'Live',
                  style: TextStyle(
                    fontSize: 12,
                    color: isStale ? p.warning : p.success,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _MeasurementsGrid(
            telemetry: telemetry,
            isStale: hasTelemetry && isStale,
          ),
          const SizedBox(height: 14),
          _TotalEnergyTile(
            totalEnergyKwh: state.currentEnergyKwh,
            analyticsLabel: 'Analytics',
            onOpenAnalytics: () => context.go(AppRoutes.analytics),
          ),
        ],
      ),
    );
  }
}

class _DashboardHeader extends StatelessWidget {
  const _DashboardHeader({
    required this.deviceId,
    required this.connection,
    required this.lastSeenAt,
  });

  final String deviceId;
  final MqttConnectionInfo connection;
  final DateTime? lastSeenAt;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.asset(
            'assets/icons/app_logo.png',
            width: 40,
            height: 40,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              width: 40,
              height: 40,
              color: p.accent.withValues(alpha: 0.16),
              child: Icon(
                Icons.electric_bolt_rounded,
                color: p.accent,
                size: 22,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                MeterConstants.appName,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                '$deviceId · Updated ${Formatters.relativeTime(lastSeenAt)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: p.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        ConnectionStatusPill(status: connection.status, compact: true),
      ],
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.balance,
    required this.isStale,
    required this.isPending,
    required this.onQuickTopUp,
    required this.onCustomTopUp,
  });

  final double? balance;
  final bool isStale;
  final bool isPending;
  final VoidCallback? onQuickTopUp;
  final VoidCallback? onCustomTopUp;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasBal = balance != null;
    final isLow =
        hasBal &&
        balance! > 0 &&
        balance! <= MeterConstants.lowBalanceThreshold;
    final isEmpty = hasBal && balance! <= 0;

    final Color statusColor = !hasBal
        ? p.textSecondary
        : isEmpty
        ? p.error
        : isLow
        ? p.warning
        : p.accent;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: statusColor.withValues(alpha: hasBal ? 0.45 : 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Prepaid Balance',
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (hasBal)
                Text(
                  isEmpty
                      ? 'Depleted'
                      : isLow
                      ? 'Low Credit'
                      : 'Active',
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                hasBal ? Formatters.currency(balance!) : '--.--',
                style: TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w800,
                  color: isStale && hasBal
                      ? p.textPrimary.withValues(alpha: 0.7)
                      : p.textPrimary,
                  letterSpacing: -1.0,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                MeterConstants.currency,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: FilledButton.icon(
                  onPressed: onQuickTopUp,
                  icon: isPending
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.accentContrast,
                          ),
                        )
                      : const Icon(Icons.add_circle_outline_rounded, size: 18),
                  label: Text(
                    isPending ? 'Waiting Ack...' : 'Add Credit (+5 EGP)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  onPressed: onCustomTopUp,
                  child: const Text(
                    'Custom',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PowerControlCard extends StatelessWidget {
  const _PowerControlCard({
    required this.title,
    required this.manualOff,
    required this.relayState,
    required this.supplyStatus,
    required this.canControl,
    required this.isPending,
    required this.onPowerOn,
    required this.onPowerOff,
  });

  final String title;
  final bool? manualOff;
  final bool? relayState;
  final SupplyStatus supplyStatus;
  final bool canControl;
  final bool isPending;
  final VoidCallback onPowerOn;
  final VoidCallback onPowerOff;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final Color stateColor = switch (supplyStatus) {
      SupplyStatus.on => p.success,
      SupplyStatus.starting => p.info,
      SupplyStatus.manualOff => p.warning,
      SupplyStatus.noBalance || SupplyStatus.offline => p.error,
      SupplyStatus.relayOff || SupplyStatus.unknown => p.textSecondary,
    };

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
              Icon(
                Icons.power_settings_new_rounded,
                color: stateColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                supplyStatus.headline,
                style: TextStyle(
                  color: stateColor,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _RelayChip(
                  label: 'Manual Setting',
                  value: manualOff == null ? '--' : (manualOff! ? 'OFF' : 'ON'),
                  isOn: manualOff == false,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _RelayChip(
                  label: 'Actual Relay',
                  value: relayState == null
                      ? '--'
                      : (relayState! ? 'ON' : 'OFF'),
                  isOn: relayState == true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: canControl && manualOff != false
                      ? onPowerOn
                      : null,
                  child: isPending && manualOff != false
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.accentContrast,
                          ),
                        )
                      : const Text('Power ON'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: canControl && manualOff != true
                      ? onPowerOff
                      : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.error,
                    side: BorderSide(color: p.error.withValues(alpha: 0.45)),
                  ),
                  child: const Text('Power OFF'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RelayChip extends StatelessWidget {
  const _RelayChip({
    required this.label,
    required this.value,
    required this.isOn,
  });

  final String label;
  final String value;
  final bool isOn;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasValue = value != '--';
    final color = !hasValue ? p.textSecondary : (isOn ? p.success : p.error);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.surfaceSecondary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: p.textSecondary),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _MeasurementsGrid extends StatelessWidget {
  const _MeasurementsGrid({required this.telemetry, required this.isStale});

  final dynamic telemetry;
  final bool isStale;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasData = telemetry != null;

    final currentDisplay = hasData
        ? Formatters.currentParts(telemetry.current as double)
        : (value: '--', unit: 'A');

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth > 620 ? 4 : 2;
        return GridView.count(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: crossAxisCount == 4 ? 1.25 : 1.45,
          children: [
            MetricCard(
              title: 'Voltage',
              value: hasData
                  ? Formatters.voltage(telemetry.voltage as double)
                  : '--',
              unit: 'V',
              accentColor: p.voltage,
              icon: Icons.bolt_rounded,
              isStale: isStale,
            ),
            MetricCard(
              title: 'Current',
              value: currentDisplay.value,
              unit: currentDisplay.unit,
              accentColor: p.current,
              icon: Icons.waves_rounded,
              isStale: isStale,
            ),
            MetricCard(
              title: 'Power',
              value: hasData
                  ? Formatters.power(telemetry.power as double)
                  : '--',
              unit: 'W',
              accentColor: p.power,
              icon: Icons.speed_rounded,
              isStale: isStale,
            ),
            MetricCard(
              title: 'Power Factor',
              value: hasData
                  ? Formatters.powerFactor(telemetry.powerFactor as double)
                  : '--',
              unit: 'PF',
              accentColor: p.powerFactor,
              icon: Icons.graphic_eq_rounded,
              isStale: isStale,
            ),
          ],
        );
      },
    );
  }
}

class _TotalEnergyTile extends StatelessWidget {
  const _TotalEnergyTile({
    required this.totalEnergyKwh,
    required this.analyticsLabel,
    required this.onOpenAnalytics,
  });

  final double? totalEnergyKwh;
  final String analyticsLabel;
  final VoidCallback onOpenAnalytics;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Icon(Icons.energy_savings_leaf_outlined, color: p.accent, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Total Consumed Energy',
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  totalEnergyKwh != null
                      ? '${Formatters.energyKwh(totalEnergyKwh!)} kWh'
                      : '-- kWh',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: onOpenAnalytics,
            icon: const Icon(Icons.insights_rounded, size: 18),
            label: Text(analyticsLabel),
          ),
        ],
      ),
    );
  }
}
