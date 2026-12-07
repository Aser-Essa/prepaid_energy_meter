import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../constants/meter_constants.dart';

/// Immutable configuration resolved from `--dart-define`, untracked `.env`,
/// secure local overrides, and non-secret EMQX defaults.
@immutable
class AppMqttConfig {
  const AppMqttConfig({
    required this.host,
    required this.tlsPort,
    required this.wssPort,
    required this.username,
    required this.password,
    required this.deviceId,
    required this.staleSeconds,
    required this.commandTimeoutSeconds,
  });

  final String host;
  final int tlsPort;
  final int wssPort;
  final String username;
  final String password;
  final String deviceId;
  final int staleSeconds;
  final int commandTimeoutSeconds;

  bool get hasValidCredentials {
    final userLower = username.trim().toLowerCase();
    final passLower = password.trim().toLowerCase();
    return sanitizeHost(host).isNotEmpty &&
        deviceId.trim().isNotEmpty &&
        !MeterConstants.placeholderTokens.contains(userLower) &&
        !MeterConstants.placeholderTokens.contains(passLower);
  }

  /// Guards against accidentally entering an EMQX Management REST API host/port.
  bool get looksLikeManagementApi {
    final clean = sanitizeHost(host).toLowerCase();
    return clean.startsWith('api.') ||
        host.toLowerCase().contains('/api/') ||
        tlsPort == 8443 ||
        tlsPort == 18083;
  }

  /// Strips URL schemes (`mqtt://`, `https://`, etc.), paths, and `:port` suffixes.
  static String sanitizeHost(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return '';
    final schemeIdx = value.indexOf('://');
    if (schemeIdx != -1) {
      value = value.substring(schemeIdx + 3);
    }
    final slashIdx = value.indexOf('/');
    if (slashIdx != -1) {
      value = value.substring(0, slashIdx);
    }
    final colonIdx = value.indexOf(':');
    if (colonIdx != -1) {
      value = value.substring(0, colonIdx);
    }
    return value.trim();
  }

  String get topicPrefix => 'prepaid-meter/${deviceId.trim()}';
  String get telemetryTopic => '$topicPrefix/telemetry';
  String get statusTopic => '$topicPrefix/status';
  String get commandsTopic => '$topicPrefix/commands';
  String get responsesTopic => '$topicPrefix/responses';
  String get eventsTopic => '$topicPrefix/events';

  AppMqttConfig copyWith({
    String? host,
    int? tlsPort,
    int? wssPort,
    String? username,
    String? password,
    String? deviceId,
    int? staleSeconds,
    int? commandTimeoutSeconds,
  }) {
    return AppMqttConfig(
      host: host ?? this.host,
      tlsPort: tlsPort ?? this.tlsPort,
      wssPort: wssPort ?? this.wssPort,
      username: username ?? this.username,
      password: password ?? this.password,
      deviceId: deviceId ?? this.deviceId,
      staleSeconds: staleSeconds ?? this.staleSeconds,
      commandTimeoutSeconds:
          commandTimeoutSeconds ?? this.commandTimeoutSeconds,
    );
  }
}

/// Loads build-time `--dart-define` values and optional `.env` files safely
/// without crashing if `.env` is not present.
class EnvLoader {
  static const String _defineHost = String.fromEnvironment('MQTT_HOST');
  static const String _defineTlsPort = String.fromEnvironment('MQTT_TLS_PORT');
  static const String _defineWssPort = String.fromEnvironment('MQTT_WSS_PORT');
  static const String _defineUsername = String.fromEnvironment('MQTT_USERNAME');
  static const String _definePassword = String.fromEnvironment('MQTT_PASSWORD');
  static const String _defineDeviceId = String.fromEnvironment(
    'MQTT_DEVICE_ID',
  );
  static const String _defineStaleSeconds = String.fromEnvironment(
    'TELEMETRY_STALE_SECONDS',
  );
  static const String _defineCmdTimeout = String.fromEnvironment(
    'COMMAND_TIMEOUT_SECONDS',
  );

  static bool _loaded = false;

  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;

    // 1. Try bundled untracked asset override if developer placed one at assets/env/.env
    try {
      await dotenv.load(fileName: 'assets/env/.env', isOptional: true);
      if (dotenv.isInitialized) return;
    } catch (_) {}

    // 2. Try local working-directory .env on desktop/dev hosts
    if (!kIsWeb) {
      try {
        final file = File('.env');
        if (file.existsSync()) {
          final content = file.readAsStringSync();
          if (content.trim().isNotEmpty) {
            dotenv.loadFromString(envString: content);
          }
          return;
        }
      } catch (_) {}
    }

    // 3. No .env present: rely cleanly on --dart-define and secure storage without throwing.
  }

  static String _readString(String key, String defineVal, String fallback) {
    if (defineVal.trim().isNotEmpty) return defineVal.trim();
    if (dotenv.isInitialized) {
      final envVal = dotenv.env[key];
      if (envVal != null && envVal.trim().isNotEmpty) {
        return envVal.trim();
      }
    }
    return fallback;
  }

  static int _readInt(String key, String defineVal, int fallback) {
    final raw = _readString(key, defineVal, '');
    return int.tryParse(raw) ?? fallback;
  }

  static AppMqttConfig fromEnvOnly() {
    return AppMqttConfig(
      host: AppMqttConfig.sanitizeHost(
        _readString('MQTT_HOST', _defineHost, MeterConstants.defaultMqttHost),
      ),
      tlsPort: _readInt(
        'MQTT_TLS_PORT',
        _defineTlsPort,
        MeterConstants.defaultMqttTlsPort,
      ),
      wssPort: _readInt(
        'MQTT_WSS_PORT',
        _defineWssPort,
        MeterConstants.defaultMqttWssPort,
      ),
      username: _readString('MQTT_USERNAME', _defineUsername, ''),
      password: _readString('MQTT_PASSWORD', _definePassword, ''),
      deviceId: _readString(
        'MQTT_DEVICE_ID',
        _defineDeviceId,
        MeterConstants.defaultDeviceId,
      ),
      staleSeconds: _readInt(
        'TELEMETRY_STALE_SECONDS',
        _defineStaleSeconds,
        MeterConstants.defaultStaleSeconds,
      ),
      commandTimeoutSeconds: _readInt(
        'COMMAND_TIMEOUT_SECONDS',
        _defineCmdTimeout,
        MeterConstants.defaultCommandTimeoutSeconds,
      ),
    );
  }
}
