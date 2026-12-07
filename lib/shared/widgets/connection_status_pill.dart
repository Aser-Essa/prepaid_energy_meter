import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../services/mqtt/mqtt_connection_state.dart';

class ConnectionStatusPill extends StatefulWidget {
  const ConnectionStatusPill({
    super.key,
    required this.status,
    this.compact = false,
  });

  final MqttConnectionStatus status;
  final bool compact;

  @override
  State<ConnectionStatusPill> createState() => _ConnectionStatusPillState();
}

class _ConnectionStatusPillState extends State<ConnectionStatusPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    if (widget.status == MqttConnectionStatus.connected) {
      _pulseCtrl.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant ConnectionStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.status == MqttConnectionStatus.connected) {
      if (!_pulseCtrl.isAnimating) {
        _pulseCtrl.repeat(reverse: true);
      }
    } else if (_pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (Color color, IconData icon) = switch (widget.status) {
      MqttConnectionStatus.connected => (p.success, Icons.wifi_rounded),
      MqttConnectionStatus.connecting => (p.info, Icons.sync_rounded),
      MqttConnectionStatus.reconnecting => (
        p.warning,
        Icons.sync_problem_rounded,
      ),
      MqttConnectionStatus.unconfigured => (p.warning, Icons.vpn_key_outlined),
      MqttConnectionStatus.error => (p.error, Icons.error_outline_rounded),
      MqttConnectionStatus.disconnected => (
        p.textSecondary,
        Icons.cloud_off_rounded,
      ),
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: widget.compact ? 10 : 12,
        vertical: widget.compact ? 5 : 6,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.status == MqttConnectionStatus.connected)
            FadeTransition(
              opacity: Tween<double>(begin: 0.45, end: 1.0).animate(_pulseCtrl),
              child: Icon(icon, size: 14, color: color),
            )
          else
            Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            widget.status.label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
