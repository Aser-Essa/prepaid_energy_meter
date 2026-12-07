import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/app_env_config.dart';
import '../../core/constants/meter_constants.dart';
import '../../data/local/app_database.dart';
import '../../data/models/analytics_summary.dart';
import '../../data/models/meter_command.dart';
import '../../data/models/meter_status.dart';
import '../../data/models/meter_telemetry.dart';
import '../../data/models/supply_status.dart';
import '../../data/repositories/analytics_calculator.dart';
import '../../data/repositories/config_repository.dart';
import '../../services/mqtt/mqtt_connection_state.dart';
import '../../services/mqtt/mqtt_service.dart';

enum AlertSeverity { info, success, warning, critical }

@immutable
class InAppBannerAlert {
  const InAppBannerAlert({
    required this.id,
    required this.title,
    required this.message,
    required this.severity,
    required this.timestamp,
  });

  final String id;
  final String title;
  final String message;
  final AlertSeverity severity;
  final DateTime timestamp;
}

@immutable
class MeterDashboardState {
  const MeterDashboardState({
    required this.initialized,
    required this.preferences,
    required this.connection,
    required this.commandState,
    required this.selectedRange,
    required this.analytics,
    this.latestTelemetry,
    this.latestStatus,
    this.isTelemetryStale = false,
    this.activeAlert,
  });

  final bool initialized;
  final AppPreferencesState preferences;
  final MqttConnectionInfo connection;
  final MeterTelemetry? latestTelemetry;
  final MeterStatus? latestStatus;
  final bool isTelemetryStale;
  final CommandExecutionState commandState;
  final AnalyticsTimeRange selectedRange;
  final AnalyticsSummary analytics;
  final InAppBannerAlert? activeAlert;

  bool get isBrokerConnected =>
      connection.status == MqttConnectionStatus.connected;

  bool get isDeviceOnline {
    if (!isBrokerConnected) return false;
    if (latestStatus != null && !latestStatus!.online) return false;
    if (latestTelemetry == null && latestStatus == null) return false;
    return !isTelemetryStale;
  }

  /// Manual operating mode requested by the user (true = OFF, false = ON).
  bool? get manualOff => latestStatus?.manualOff ?? latestTelemetry?.manualOff;

  /// Actual physical relay state reported by ESP32.
  bool? get actualRelayState => latestStatus?.online == false
      ? false
      : (latestTelemetry?.relayState ?? latestStatus?.relayState);

  SupplyStatus get effectiveSupplyStatus {
    if (latestStatus != null && !latestStatus!.online) {
      return SupplyStatus.offline;
    }
    if (latestTelemetry != null) return latestTelemetry!.supplyStatus;
    if (latestStatus != null) return latestStatus!.supplyStatus;
    return SupplyStatus.unknown;
  }

  DateTime? get lastSeenAt {
    final tTime = latestTelemetry?.receivedAt;
    final sTime = latestStatus?.receivedAt;
    if (tTime == null) return sTime;
    if (sTime == null) return tTime;
    return tTime.isAfter(sTime) ? tTime : sTime;
  }

  double? get currentBalance =>
      latestTelemetry?.balance ?? latestStatus?.balance;
  double? get currentEnergyKwh =>
      latestTelemetry?.energyKwh ?? latestStatus?.energyKwh;
  double get activePricePerKwh =>
      latestTelemetry?.pricePerKwh ??
      latestStatus?.pricePerKwh ??
      MeterConstants.firmwarePricePerKwh;

  MeterDashboardState copyWith({
    bool? initialized,
    AppPreferencesState? preferences,
    MqttConnectionInfo? connection,
    MeterTelemetry? latestTelemetry,
    MeterStatus? latestStatus,
    bool? isTelemetryStale,
    CommandExecutionState? commandState,
    AnalyticsTimeRange? selectedRange,
    AnalyticsSummary? analytics,
    InAppBannerAlert? activeAlert,
    bool clearActiveAlert = false,
  }) {
    return MeterDashboardState(
      initialized: initialized ?? this.initialized,
      preferences: preferences ?? this.preferences,
      connection: connection ?? this.connection,
      latestTelemetry: latestTelemetry ?? this.latestTelemetry,
      latestStatus: latestStatus ?? this.latestStatus,
      isTelemetryStale: isTelemetryStale ?? this.isTelemetryStale,
      commandState: commandState ?? this.commandState,
      selectedRange: selectedRange ?? this.selectedRange,
      analytics: analytics ?? this.analytics,
      activeAlert: clearActiveAlert ? null : (activeAlert ?? this.activeAlert),
    );
  }
}

class MeterController extends Notifier<MeterDashboardState> {
  StreamSubscription<MqttConnectionInfo>? _connSub;
  StreamSubscription<MeterTelemetry>? _telemetrySub;
  StreamSubscription<MeterStatus>? _statusSub;
  Timer? _staleTimer;

  String? _lastAlertDedupeKey;
  MqttConnectionStatus? _prevConnStatus;
  bool? _prevDeviceOnline;

  ConfigRepository get _configRepo => ref.read(configRepositoryProvider);
  MeterLocalStore get _localStore => ref.read(localStoreProvider);
  MqttService get _mqtt => ref.read(mqttServiceProvider);

  @override
  MeterDashboardState build() {
    ref.onDispose(_cleanup);

    const initialConfig = AppMqttConfig(
      host: MeterConstants.defaultMqttHost,
      tlsPort: MeterConstants.defaultMqttTlsPort,
      wssPort: MeterConstants.defaultMqttWssPort,
      username: '',
      password: '',
      deviceId: MeterConstants.defaultDeviceId,
      staleSeconds: MeterConstants.defaultStaleSeconds,
      commandTimeoutSeconds: MeterConstants.defaultCommandTimeoutSeconds,
    );

    const initialPrefs = AppPreferencesState(
      mqttConfig: initialConfig,
      clientId: 'smartmeter-app',
      themeMode: ThemeMode.dark,
      hasStoredOverrides: false,
    );

    Future.microtask(initialize);

    return MeterDashboardState(
      initialized: false,
      preferences: initialPrefs,
      connection: _mqtt.currentConnectionInfo,
      commandState: const CommandExecutionState.idle(),
      selectedRange: AnalyticsTimeRange.h1,
      analytics: const AnalyticsSummary.empty(AnalyticsTimeRange.h1),
    );
  }

  Future<void> initialize() async {
    await _localStore.init();
    final prefs = await _configRepo.load();
    final deviceId = prefs.mqttConfig.deviceId;

    final cachedTelemetry = await _localStore.getLatestTelemetry(deviceId);
    final analytics = await _computeAnalytics(deviceId, state.selectedRange);

    final isStale = _computeStale(
      cachedTelemetry?.receivedAt,
      prefs.mqttConfig.staleSeconds,
    );

    state = state.copyWith(
      initialized: true,
      preferences: prefs,
      latestTelemetry: cachedTelemetry,
      isTelemetryStale: isStale,
      analytics: analytics,
    );

    _bindStreams();
    _startStaleMonitor();

    await _mqtt.configureAndConnect(
      config: prefs.mqttConfig,
      clientId: prefs.clientId,
    );
  }

  void _bindStreams() {
    _connSub?.cancel();
    _telemetrySub?.cancel();
    _statusSub?.cancel();

    _connSub = _mqtt.connectionStream.listen(_onConnectionUpdate);
    _telemetrySub = _mqtt.telemetryStream.listen(_onTelemetry);
    _statusSub = _mqtt.statusStream.listen(_onStatus);
  }

  void _startStaleMonitor() {
    _staleTimer?.cancel();
    _staleTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final stale = _computeStale(
        state.latestTelemetry?.receivedAt,
        state.preferences.mqttConfig.staleSeconds,
      );
      if (stale != state.isTelemetryStale) {
        state = state.copyWith(isTelemetryStale: stale);
      }
    });
  }

  bool _computeStale(DateTime? lastReceived, int staleSeconds) {
    if (lastReceived == null) return false;
    return DateTime.now().difference(lastReceived).inSeconds >= staleSeconds;
  }

  void _onConnectionUpdate(MqttConnectionInfo info) {
    final prev = _prevConnStatus;
    _prevConnStatus = info.status;

    state = state.copyWith(connection: info);

    if (prev == MqttConnectionStatus.connected &&
        (info.status == MqttConnectionStatus.reconnecting ||
            info.status == MqttConnectionStatus.error)) {
      _raiseAlert(
        dedupeKey: 'mqtt_lost',
        title: 'MQTT Connection Lost',
        message:
            'Disconnected from EMQX broker. Attempting automatic reconnection.',
        severity: AlertSeverity.warning,
      );
    } else if (prev != null &&
        prev != MqttConnectionStatus.connected &&
        info.status == MqttConnectionStatus.connected) {
      _raiseAlert(
        dedupeKey: 'mqtt_restored',
        title: 'MQTT Connected',
        message: 'Connected securely to EMQX Serverless.',
        severity: AlertSeverity.success,
      );
    }
  }

  Future<void> _onTelemetry(MeterTelemetry telemetry) async {
    await _localStore.insertTelemetry(telemetry);
    final analytics = await _computeAnalytics(
      telemetry.deviceId,
      state.selectedRange,
    );

    if (telemetry.isDepleted) {
      _raiseAlert(
        dedupeKey: 'balance_depleted',
        title: 'Balance Depleted',
        message:
            'Prepaid credit reached 0.00 EGP. ESP32 disconnected electricity.',
        severity: AlertSeverity.critical,
      );
    } else if (telemetry.isLowBalance) {
      _raiseAlert(
        dedupeKey: 'low_balance',
        title: 'Low Prepaid Balance',
        message:
            'Remaining balance is ${telemetry.balance.toStringAsFixed(2)} EGP.',
        severity: AlertSeverity.warning,
      );
    } else if (telemetry.balance > MeterConstants.lowBalanceThreshold &&
        (_lastAlertDedupeKey == 'low_balance' ||
            _lastAlertDedupeKey == 'balance_depleted')) {
      _lastAlertDedupeKey = null;
    }

    state = state.copyWith(
      latestTelemetry: telemetry,
      isTelemetryStale: false,
      analytics: analytics,
    );
  }

  void _onStatus(MeterStatus status) {
    final prevOnline = _prevDeviceOnline;
    _prevDeviceOnline = status.online;

    state = state.copyWith(latestStatus: status);

    if (prevOnline == true && !status.online) {
      _raiseAlert(
        dedupeKey: 'device_offline',
        title: 'ESP32 Meter Offline',
        message: 'Broker received device offline status. Offline metering continues locally.',
        severity: AlertSeverity.warning,
      );
    } else if (prevOnline == false && status.online) {
      _raiseAlert(
        dedupeKey: 'device_online',
        title: 'ESP32 Meter Online',
        message: 'ESP32 meter reconnected and published live status.',
        severity: AlertSeverity.success,
      );
    }
  }

  void _raiseAlert({
    required String dedupeKey,
    required String title,
    required String message,
    required AlertSeverity severity,
  }) {
    if (_lastAlertDedupeKey == dedupeKey) return;
    _lastAlertDedupeKey = dedupeKey;
    state = state.copyWith(
      activeAlert: InAppBannerAlert(
        id: '${dedupeKey}_${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        message: message,
        severity: severity,
        timestamp: DateTime.now(),
      ),
    );
  }

  void dismissAlert() {
    state = state.copyWith(clearActiveAlert: true);
  }

  Future<void> setAnalyticsRange(AnalyticsTimeRange range) async {
    final analytics = await _computeAnalytics(
      state.preferences.mqttConfig.deviceId,
      range,
    );
    state = state.copyWith(selectedRange: range, analytics: analytics);
  }

  Future<AnalyticsSummary> _computeAnalytics(
    String deviceId,
    AnalyticsTimeRange range,
  ) async {
    final since = DateTime.now().subtract(const Duration(days: 30));
    final samples = await _localStore.getTelemetrySamples(
      deviceId,
      since: since,
    );
    return AnalyticsCalculator.compute(allSamples30d: samples, range: range);
  }

  Future<CommandResponse?> setManualPower(bool enablePower) async {
    return _executeCommand(
      type: MeterCommandType.setPower,
      pendingMessage: enablePower
          ? 'Sending Power ON request to ESP32...'
          : 'Sending Power OFF request to ESP32...',
      invoke: () => _mqtt.sendCommand(
        type: MeterCommandType.setPower,
        powerValue: enablePower,
      ),
    );
  }

  Future<CommandResponse?> addCredit(double amount) async {
    if (amount <= 0 || amount > MeterConstants.maxCreditPerRequest) {
      state = state.copyWith(
        commandState: CommandExecutionState(
          status: CommandExecutionStatus.failed,
          commandType: MeterCommandType.addCredit,
          message:
              'Credit amount must be between 0.01 and ${MeterConstants.maxCreditPerRequest.toStringAsFixed(0)} EGP.',
          completedAt: DateTime.now(),
        ),
      );
      return null;
    }

    return _executeCommand(
      type: MeterCommandType.addCredit,
      pendingMessage:
          'Awaiting ESP32 confirmation for +${amount.toStringAsFixed(2)} EGP...',
      invoke: () => _mqtt.sendCommand(
        type: MeterCommandType.addCredit,
        creditAmount: amount,
      ),
    );
  }

  Future<CommandResponse?> requestDeviceStatus() async {
    return _executeCommand(
      type: MeterCommandType.getStatus,
      pendingMessage: 'Requesting live status from ESP32...',
      invoke: () => _mqtt.sendCommand(type: MeterCommandType.getStatus),
    );
  }

  Future<CommandResponse?> _executeCommand({
    required MeterCommandType type,
    required String pendingMessage,
    required Future<CommandResponse> Function() invoke,
  }) async {
    state = state.copyWith(
      commandState: CommandExecutionState(
        status: CommandExecutionStatus.pending,
        commandType: type,
        message: pendingMessage,
        sentAt: DateTime.now(),
      ),
    );

    try {
      final response = await invoke();
      state = state.copyWith(
        commandState: CommandExecutionState(
          status: response.isSuccess
              ? CommandExecutionStatus.succeeded
              : CommandExecutionStatus.failed,
          requestId: response.requestId,
          commandType: type,
          message: response.message,
          completedAt: DateTime.now(),
          response: response,
        ),
      );

      if (!response.isSuccess) {
        _raiseAlert(
          dedupeKey: 'cmd_fail_${response.requestId}',
          title: 'Command Rejected',
          message: response.message,
          severity: AlertSeverity.warning,
        );
      }
      return response;
    } on MqttCommandTimeoutException catch (e) {
      state = state.copyWith(
        commandState: CommandExecutionState(
          status: CommandExecutionStatus.timedOut,
          commandType: type,
          message: e.message,
          completedAt: DateTime.now(),
        ),
      );
      _raiseAlert(
        dedupeKey: 'cmd_timeout_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Command Timed Out',
        message: e.message,
        severity: AlertSeverity.critical,
      );
      return null;
    } catch (e) {
      state = state.copyWith(
        commandState: CommandExecutionState(
          status: CommandExecutionStatus.failed,
          commandType: type,
          message: e.toString(),
          completedAt: DateTime.now(),
        ),
      );
      return null;
    }
  }

  Future<void> reconnect() async {
    await _mqtt.reconnectNow();
  }

  void disconnect() {
    _mqtt.disconnect();
  }

  Future<void> updateConnectionSettings({
    required String host,
    required int tlsPort,
    required int wssPort,
    required String deviceId,
    String? username,
    String? password,
    int staleSeconds = MeterConstants.defaultStaleSeconds,
  }) async {
    await _configRepo.saveConnectionSettings(
      host: host,
      tlsPort: tlsPort,
      wssPort: wssPort,
      deviceId: deviceId,
      username: username,
      password: password,
      staleSeconds: staleSeconds,
    );
    final updated = await _configRepo.load();
    final analytics = await _computeAnalytics(
      updated.mqttConfig.deviceId,
      state.selectedRange,
    );

    state = state.copyWith(preferences: updated, analytics: analytics);

    await _mqtt.configureAndConnect(
      config: updated.mqttConfig,
      clientId: updated.clientId,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _configRepo.saveThemeMode(mode);
    state = state.copyWith(
      preferences: state.preferences.copyWith(themeMode: mode),
    );
  }

  Future<void> clearLocalHistory() async {
    final deviceId = state.preferences.mqttConfig.deviceId;
    await _localStore.clearHistory(deviceId);
    state = state.copyWith(
      analytics: AnalyticsSummary.empty(state.selectedRange),
    );
  }

  void handleAppLifecycle(AppLifecycleState lifecycleState) {
    if (lifecycleState == AppLifecycleState.resumed &&
        state.initialized &&
        state.preferences.mqttConfig.hasValidCredentials &&
        !_mqtt.isConnected &&
        state.connection.status != MqttConnectionStatus.disconnected) {
      _mqtt.reconnectNow();
    }
  }

  void _cleanup() {
    _staleTimer?.cancel();
    _connSub?.cancel();
    _telemetrySub?.cancel();
    _statusSub?.cancel();
  }
}

final configRepositoryProvider = Provider<ConfigRepository>((ref) {
  return ConfigRepository();
});

final localStoreProvider = Provider<MeterLocalStore>((ref) {
  return createPlatformLocalStore();
});

final mqttServiceProvider = Provider<MqttService>((ref) {
  final service = MqttService();
  ref.onDispose(service.dispose);
  return service;
});

final meterControllerProvider =
    NotifierProvider<MeterController, MeterDashboardState>(MeterController.new);
