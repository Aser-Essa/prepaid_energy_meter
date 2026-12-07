import 'package:flutter/foundation.dart';

enum MqttConnectionStatus {
  unconfigured,
  disconnected,
  connecting,
  connected,
  reconnecting,
  error;

  String get label {
    switch (this) {
      case MqttConnectionStatus.unconfigured:
        return 'Setup Required';
      case MqttConnectionStatus.disconnected:
        return 'Disconnected';
      case MqttConnectionStatus.connecting:
        return 'Connecting';
      case MqttConnectionStatus.connected:
        return 'Connected';
      case MqttConnectionStatus.reconnecting:
        return 'Reconnecting';
      case MqttConnectionStatus.error:
        return 'Connection Error';
    }
  }
}

@immutable
class MqttConnectionInfo {
  const MqttConnectionInfo({
    required this.status,
    required this.host,
    required this.port,
    required this.useWebSocket,
    required this.clientId,
    required this.deviceId,
    this.lastError,
    this.reconnectAttempt = 0,
  });

  final MqttConnectionStatus status;
  final String host;
  final int port;
  final bool useWebSocket;
  final String clientId;
  final String deviceId;
  final String? lastError;
  final int reconnectAttempt;

  MqttConnectionInfo copyWith({
    MqttConnectionStatus? status,
    String? host,
    int? port,
    bool? useWebSocket,
    String? clientId,
    String? deviceId,
    String? lastError,
    bool clearLastError = false,
    int? reconnectAttempt,
  }) {
    return MqttConnectionInfo(
      status: status ?? this.status,
      host: host ?? this.host,
      port: port ?? this.port,
      useWebSocket: useWebSocket ?? this.useWebSocket,
      clientId: clientId ?? this.clientId,
      deviceId: deviceId ?? this.deviceId,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      reconnectAttempt: reconnectAttempt ?? this.reconnectAttempt,
    );
  }
}
