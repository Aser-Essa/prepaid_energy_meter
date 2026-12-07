import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';

class StaleDataBanner extends StatelessWidget {
  const StaleDataBanner({
    super.key,
    required this.isBrokerConnected,
    required this.isDeviceOnline,
    required this.isStale,
    required this.lastSeenAt,
    required this.onReconnect,
  });

  final bool isBrokerConnected;
  final bool isDeviceOnline;
  final bool isStale;
  final DateTime? lastSeenAt;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    if (isBrokerConnected && isDeviceOnline && !isStale) {
      return const SizedBox.shrink();
    }
    if (lastSeenAt == null && isBrokerConnected) {
      return const SizedBox.shrink();
    }

    final p = context.palette;
    final String title;
    final String detail;
    final Color color;

    if (!isBrokerConnected) {
      color = p.warning;
      title = 'MQTT Broker Disconnected';
      detail = lastSeenAt == null
          ? 'Connect to EMQX to receive live meter readings.'
          : 'Showing cached reading from ${Formatters.relativeTime(lastSeenAt)}. Not live.';
    } else if (!isDeviceOnline) {
      color = p.error;
      title = 'ESP32 Meter Offline';
      detail = lastSeenAt == null
          ? 'Device has not reported online yet. Local prepaid metering continues on hardware.'
          : 'Last seen ${Formatters.relativeTime(lastSeenAt)}. Readings below are not live.';
    } else {
      color = p.warning;
      title = 'Telemetry Stale';
      detail =
          'No fresh reading received since ${Formatters.relativeTime(lastSeenAt)}.';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.sensors_off_rounded, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(color: p.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          if (!isBrokerConnected)
            TextButton(onPressed: onReconnect, child: const Text('Reconnect')),
        ],
      ),
    );
  }
}
