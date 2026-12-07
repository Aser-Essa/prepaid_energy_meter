import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_env_config.dart';
import '../../../core/constants/meter_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/repositories/meter_repository.dart';
import '../../../services/mqtt/mqtt_connection_state.dart';
import '../../../shared/widgets/connection_status_pill.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _hostCtrl;
  late final TextEditingController _tlsPortCtrl;
  late final TextEditingController _wssPortCtrl;
  late final TextEditingController _deviceIdCtrl;
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _passwordCtrl;
  bool _obscurePassword = true;
  bool _syncedControllers = false;

  @override
  void initState() {
    super.initState();
    _hostCtrl = TextEditingController();
    _tlsPortCtrl = TextEditingController();
    _wssPortCtrl = TextEditingController();
    _deviceIdCtrl = TextEditingController();
    _usernameCtrl = TextEditingController();
    _passwordCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _tlsPortCtrl.dispose();
    _wssPortCtrl.dispose();
    _deviceIdCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _syncFromState(MeterDashboardState state) {
    if (_syncedControllers || !state.initialized) return;
    _syncedControllers = true;
    final cfg = state.preferences.mqttConfig;
    _hostCtrl.text = cfg.host;
    _tlsPortCtrl.text = cfg.tlsPort.toString();
    _wssPortCtrl.text = cfg.wssPort.toString();
    _deviceIdCtrl.text = cfg.deviceId;
    _usernameCtrl.text = cfg.username;
  }

  Future<void> _saveSettings() async {
    if (!_formKey.currentState!.validate()) return;

    final cleanHost = AppMqttConfig.sanitizeHost(_hostCtrl.text);
    _hostCtrl.text = cleanHost;

    await ref
        .read(meterControllerProvider.notifier)
        .updateConnectionSettings(
          host: cleanHost,
          tlsPort: int.parse(_tlsPortCtrl.text.trim()),
          wssPort: int.parse(_wssPortCtrl.text.trim()),
          deviceId: _deviceIdCtrl.text.trim(),
          username: _usernameCtrl.text.trim(),
          password: _passwordCtrl.text.isNotEmpty ? _passwordCtrl.text : null,
        );
    _passwordCtrl.clear();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Connection settings saved. Reconnecting...'),
      ),
    );
  }

  Future<void> _confirmClearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Analytics History'),
        content: const Text(
          'Remove locally saved telemetry samples used for charts?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await ref.read(meterControllerProvider.notifier).clearLocalHistory();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Local analytics history cleared.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final state = ref.watch(meterControllerProvider);
    _syncFromState(state);

    final conn = state.connection;
    final prefs = state.preferences;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Settings',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            ConnectionStatusPill(status: conn.status, compact: true),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.border),
          ),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MQTT Connection',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (conn.lastError != null && conn.lastError!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.error.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      conn.lastError!,
                      style: TextStyle(fontSize: 12, color: p.error),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _hostCtrl,
                  decoration: const InputDecoration(labelText: 'Broker Host'),
                  validator: (v) {
                    final clean = AppMqttConfig.sanitizeHost(v ?? '');
                    if (clean.isEmpty) return 'Host required';
                    if (clean.toLowerCase().startsWith('api.')) {
                      return 'Use MQTT broker host, not API host';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _tlsPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'TLS Port',
                        ),
                        validator: (v) =>
                            int.tryParse(v ?? '') == null ? 'Invalid' : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _wssPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'WSS Port',
                        ),
                        validator: (v) =>
                            int.tryParse(v ?? '') == null ? 'Invalid' : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _deviceIdCtrl,
                  decoration: const InputDecoration(labelText: 'Device ID'),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Device ID required'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _usernameCtrl,
                  decoration: const InputDecoration(labelText: 'EMQX Username'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _passwordCtrl,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    labelText: 'EMQX Password',
                    hintText: prefs.mqttConfig.hasValidCredentials
                        ? 'Configured (enter new to replace)'
                        : 'Enter EMQX password',
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saveSettings,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('Save & Connect'),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => ref
                            .read(meterControllerProvider.notifier)
                            .reconnect(),
                        child: const Text('Reconnect'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: conn.status == MqttConnectionStatus.connected
                            ? () => ref
                                  .read(meterControllerProvider.notifier)
                                  .disconnect()
                            : null,
                        child: const Text('Disconnect'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Preferences',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('System'),
                    ),
                  ],
                  selected: {prefs.themeMode},
                  onSelectionChanged: (sel) => ref
                      .read(meterControllerProvider.notifier)
                      .setThemeMode(sel.first),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                '${MeterConstants.appName} v${MeterConstants.appVersion}',
                style: TextStyle(fontSize: 12, color: p.textSecondary),
              ),
            ),
            TextButton(
              onPressed: _confirmClearHistory,
              style: TextButton.styleFrom(foregroundColor: p.error),
              child: const Text('Clear Analytics Data'),
            ),
          ],
        ),
      ],
    );
  }
}
