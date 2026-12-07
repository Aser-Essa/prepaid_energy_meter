import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/app_env_config.dart';
import '../../core/constants/meter_constants.dart';
import '../../data/models/meter_command.dart';
import '../../data/models/meter_status.dart';
import '../../data/models/meter_telemetry.dart';
import 'mqtt_connection_state.dart';
import 'mqtt_transport.dart';

class _PendingCommandEntry {
  _PendingCommandEntry({
    required this.command,
    required this.completer,
    required this.timer,
  });

  final MeterCommand command;
  final Completer<CommandResponse> completer;
  final Timer timer;
}

class MqttCommandTimeoutException implements Exception {
  const MqttCommandTimeoutException(this.message);
  final String message;

  @override
  String toString() => message;
}

class MqttDuplicateCommandException implements Exception {
  const MqttDuplicateCommandException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Manages EMQX TLS/WSS connection lifecycle, topic subscriptions, defensive JSON parsing,
/// exponential backoff reconnection, and request-ID correlated commands.
class MqttService {
  MqttService({MqttTransport? transport, Uuid? uuid})
    : _transport = transport ?? createPlatformMqttTransport(),
      _uuid = uuid ?? const Uuid() {
    _packetSub = _transport.incomingMessages.listen(_handlePacket);
    _disconnectSub = _transport.onDisconnected.listen(
      _handleUnexpectedDisconnect,
    );
  }

  final MqttTransport _transport;
  final Uuid _uuid;

  StreamSubscription<IncomingMqttPacket>? _packetSub;
  StreamSubscription<void>? _disconnectSub;
  Timer? _reconnectTimer;

  AppMqttConfig? _config;
  String _clientId = 'smartmeter-app';
  bool _manualDisconnect = false;
  bool _isConnecting = false;
  bool _disposed = false;

  final Map<String, _PendingCommandEntry> _pendingCommands = {};
  final Set<String> _handledResponseIds = <String>{};

  MqttConnectionInfo _connectionInfo = const MqttConnectionInfo(
    status: MqttConnectionStatus.disconnected,
    host: MeterConstants.defaultMqttHost,
    port: MeterConstants.defaultMqttTlsPort,
    useWebSocket: kIsWeb,
    clientId: 'smartmeter-app',
    deviceId: MeterConstants.defaultDeviceId,
  );

  final StreamController<MqttConnectionInfo> _connectionCtrl =
      StreamController<MqttConnectionInfo>.broadcast();
  final StreamController<MeterTelemetry> _telemetryCtrl =
      StreamController<MeterTelemetry>.broadcast();
  final StreamController<MeterStatus> _statusCtrl =
      StreamController<MeterStatus>.broadcast();
  final StreamController<CommandResponse> _responseCtrl =
      StreamController<CommandResponse>.broadcast();

  MqttConnectionInfo get currentConnectionInfo => _connectionInfo;
  bool get isConnected => _transport.isConnected;
  bool get hasPendingCommand => _pendingCommands.isNotEmpty;

  Stream<MqttConnectionInfo> get connectionStream => _connectionCtrl.stream;
  Stream<MeterTelemetry> get telemetryStream => _telemetryCtrl.stream;
  Stream<MeterStatus> get statusStream => _statusCtrl.stream;
  Stream<CommandResponse> get responseStream => _responseCtrl.stream;

  void _emitConnection(MqttConnectionInfo next) {
    _connectionInfo = next;
    if (!_connectionCtrl.isClosed) {
      _connectionCtrl.add(next);
    }
  }

  Future<void> configureAndConnect({
    required AppMqttConfig config,
    required String clientId,
  }) async {
    if (_disposed) return;

    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final cleanHost = AppMqttConfig.sanitizeHost(config.host);
    _config = config.copyWith(host: cleanHost);
    _clientId = clientId.trim().isNotEmpty
        ? clientId.trim()
        : 'smartmeter-app-${_uuid.v4().substring(0, 8)}';
    _manualDisconnect = false;

    final activePort = kIsWeb ? config.wssPort : config.tlsPort;

    if (config.looksLikeManagementApi) {
      _transport.disconnect();
      _emitConnection(
        MqttConnectionInfo(
          status: MqttConnectionStatus.error,
          host: cleanHost,
          port: activePort,
          useWebSocket: kIsWeb,
          clientId: _clientId,
          deviceId: config.deviceId,
          lastError: 'Host/port appears to be an EMQX Management API endpoint rather than the MQTT broker endpoint (8883/8084).',
        ),
      );
      return;
    }

    if (!config.hasValidCredentials) {
      _transport.disconnect();
      _emitConnection(
        MqttConnectionInfo(
          status: MqttConnectionStatus.unconfigured,
          host: cleanHost,
          port: activePort,
          useWebSocket: kIsWeb,
          clientId: _clientId,
          deviceId: config.deviceId,
          lastError: 'EMQX username and password are not configured yet.',
        ),
      );
      return;
    }

    await _connectInternal(isReconnect: false);
  }

  Future<void> reconnectNow() async {
    if (_disposed || _config == null) return;
    _reconnectTimer?.cancel();
    _manualDisconnect = false;
    await _connectInternal(isReconnect: false);
  }

  Future<void> _connectInternal({required bool isReconnect}) async {
    final config = _config;
    if (config == null || _disposed || _isConnecting) return;
    if (!config.hasValidCredentials) return;

    _isConnecting = true;
    final activePort = kIsWeb ? config.wssPort : config.tlsPort;
    final attempt = isReconnect ? _connectionInfo.reconnectAttempt + 1 : 0;

    _emitConnection(
      _connectionInfo.copyWith(
        status: isReconnect
            ? MqttConnectionStatus.reconnecting
            : MqttConnectionStatus.connecting,
        host: config.host,
        port: activePort,
        useWebSocket: kIsWeb,
        clientId: _clientId,
        deviceId: config.deviceId,
        reconnectAttempt: attempt,
        clearLastError: true,
      ),
    );

    try {
      await _transport.connect(
        host: config.host,
        tlsPort: config.tlsPort,
        wssPort: config.wssPort,
        clientId: _clientId,
        username: config.username,
        password: config.password,
      );

      if (_disposed || _manualDisconnect) {
        _transport.disconnect();
        _isConnecting = false;
        return;
      }

      // Subscribe strictly to device-scoped topics
      _transport.subscribe(config.telemetryTopic, MqttQos.atMostOnce);
      _transport.subscribe(config.statusTopic, MqttQos.atLeastOnce);
      _transport.subscribe(config.responsesTopic, MqttQos.atLeastOnce);

      _emitConnection(
        _connectionInfo.copyWith(
          status: MqttConnectionStatus.connected,
          reconnectAttempt: 0,
          clearLastError: true,
        ),
      );
    } catch (err) {
      final safeError = _sanitizeError(err.toString());
      _emitConnection(
        _connectionInfo.copyWith(
          status: MqttConnectionStatus.error,
          lastError: safeError,
          reconnectAttempt: attempt,
        ),
      );
      if (!_manualDisconnect) {
        _scheduleReconnect(attempt + 1);
      }
    } finally {
      _isConnecting = false;
    }
  }

  void _handleUnexpectedDisconnect(void _) {
    if (_disposed || _manualDisconnect) return;

    _failAllPending('MQTT connection lost before device acknowledgment.');
    _emitConnection(
      _connectionInfo.copyWith(
        status: MqttConnectionStatus.reconnecting,
        lastError:
            'Broker connection lost. Attempting automatic reconnection...',
      ),
    );
    _scheduleReconnect(_connectionInfo.reconnectAttempt + 1);
  }

  void _scheduleReconnect(int nextAttempt) {
    if (_disposed || _manualDisconnect) return;
    _reconnectTimer?.cancel();

    final expSeconds =
        MeterConstants.initialReconnectDelaySeconds *
        math.pow(2, math.min(nextAttempt - 1, 5)).toInt();
    final delaySec = math.min(
      expSeconds,
      MeterConstants.maxReconnectDelaySeconds,
    );

    _reconnectTimer = Timer(Duration(seconds: delaySec), () {
      if (!_disposed && !_manualDisconnect && !_transport.isConnected) {
        _connectInternal(isReconnect: true);
      }
    });
  }

  Future<CommandResponse> sendCommand({
    required MeterCommandType type,
    bool? powerValue,
    double? creditAmount,
    bool? confirm,
  }) async {
    final config = _config;
    if (config == null || !_transport.isConnected) {
      throw StateError(
        'Cannot send command while disconnected from MQTT broker.',
      );
    }

    // Prevent accidental duplicate submissions of the same control or top-up operation
    if (_pendingCommands.values.any((e) => e.command.type == type)) {
      throw const MqttDuplicateCommandException(
        'A request of this type is already awaiting ESP32 confirmation.',
      );
    }

    final requestId = _uuid.v4();
    final command = MeterCommand(
      requestId: requestId,
      deviceId: config.deviceId,
      type: type,
      powerValue: powerValue,
      creditAmount: creditAmount,
      confirm: confirm,
      createdAt: DateTime.now(),
    );

    final completer = Completer<CommandResponse>();
    final timeout = Duration(seconds: config.commandTimeoutSeconds);
    final timer = Timer(timeout, () {
      final entry = _pendingCommands.remove(requestId);
      if (entry != null && !entry.completer.isCompleted) {
        entry.completer.completeError(
          MqttCommandTimeoutException(
            'ESP32 did not acknowledge ${type.wireName} within ${config.commandTimeoutSeconds}s.',
          ),
        );
      }
    });

    _pendingCommands[requestId] = _PendingCommandEntry(
      command: command,
      completer: completer,
      timer: timer,
    );

    try {
      final encoded = jsonEncode(command.toJson());
      _transport.publishJson(
        config.commandsTopic,
        encoded,
        MqttQos.atLeastOnce,
      );
    } catch (e) {
      timer.cancel();
      _pendingCommands.remove(requestId);
      rethrow;
    }

    return completer.future;
  }

  void _handlePacket(IncomingMqttPacket packet) {
    final config = _config;
    if (_disposed || config == null) return;

    final now = DateTime.now();

    final dynamic decoded;
    try {
      decoded = jsonDecode(packet.payload);
      if (decoded is! Map<String, dynamic>) {
        return;
      }
    } catch (_) {
      return;
    }

    try {
      if (packet.topic == config.telemetryTopic) {
        final telemetry = MeterTelemetry.fromJson(
          decoded,
          fallbackDeviceId: config.deviceId,
          receivedAt: now,
        );
        if (!_telemetryCtrl.isClosed) {
          _telemetryCtrl.add(telemetry);
        }
      } else if (packet.topic == config.statusTopic) {
        final status = MeterStatus.fromJson(
          decoded,
          fallbackDeviceId: config.deviceId,
          receivedAt: now,
        );
        if (!_statusCtrl.isClosed) {
          _statusCtrl.add(status);
        }
      } else if (packet.topic == config.responsesTopic) {
        final response = CommandResponse.fromJson(
          decoded,
          fallbackDeviceId: config.deviceId,
          receivedAt: now,
        );
        _handleCommandResponse(response);
      }
    } on FormatException {
      // Ignore malformed payloads cleanly without disrupting live telemetry streams.
    }
  }

  void _handleCommandResponse(CommandResponse response) {
    if (_handledResponseIds.contains(response.requestId)) {
      return;
    }
    _handledResponseIds.add(response.requestId);
    if (_handledResponseIds.length > 100) {
      _handledResponseIds.remove(_handledResponseIds.first);
    }

    final pending = _pendingCommands.remove(response.requestId);
    if (pending != null) {
      pending.timer.cancel();
      if (!pending.completer.isCompleted) {
        pending.completer.complete(response);
      }
    }

    if (!_responseCtrl.isClosed) {
      _responseCtrl.add(response);
    }
  }

  void _failAllPending(String reason) {
    final entries = _pendingCommands.values.toList(growable: false);
    _pendingCommands.clear();
    for (final entry in entries) {
      entry.timer.cancel();
      if (!entry.completer.isCompleted) {
        entry.completer.completeError(StateError(reason));
      }
    }
  }

  String _sanitizeError(String raw) {
    final config = _config;
    var msg = raw;
    if (config != null && config.password.isNotEmpty) {
      msg = msg.replaceAll(config.password, '***');
    }
    return msg;
  }

  void disconnect() {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _failAllPending('Disconnected manually.');
    _transport.disconnect();
    _emitConnection(
      _connectionInfo.copyWith(
        status: MqttConnectionStatus.disconnected,
        reconnectAttempt: 0,
      ),
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _failAllPending('Service disposed.');
    _packetSub?.cancel();
    _disconnectSub?.cancel();
    _transport.dispose();
    _connectionCtrl.close();
    _telemetryCtrl.close();
    _statusCtrl.close();
    _responseCtrl.close();
  }
}
