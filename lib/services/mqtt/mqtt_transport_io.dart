import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import '../../core/config/app_env_config.dart';
import 'mqtt_transport.dart';

class IoMqttTransport implements MqttTransport {
  MqttServerClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage?>>>? _updatesSub;

  final StreamController<IncomingMqttPacket> _messageCtrl =
      StreamController<IncomingMqttPacket>.broadcast();
  final StreamController<void> _disconnectCtrl =
      StreamController<void>.broadcast();

  bool _manualDisconnect = false;

  @override
  Stream<IncomingMqttPacket> get incomingMessages => _messageCtrl.stream;

  @override
  Stream<void> get onDisconnected => _disconnectCtrl.stream;

  @override
  bool get isConnected =>
      _client?.connectionStatus?.state == MqttConnectionState.connected;

  void _debugLog(String msg) {
    if (kDebugMode) {
      debugPrint('[SmartEnergy MQTT] $msg');
    }
  }

  /// Builds a spec-compliant MQTT 3.1.1 CONNECT message (WillFlag=0, WillQoS=0).
  static MqttConnectMessage buildConnectMessage({
    required String clientId,
    required String username,
    required String password,
  }) {
    return MqttConnectMessage()
        .withClientIdentifier(clientId)
        .withProtocolName(MqttClientConstants.mqttV311ProtocolName)
        .withProtocolVersion(MqttClientConstants.mqttV311ProtocolVersion)
        .authenticateAs(username, password)
        .startClean();
  }

  @override
  Future<void> connect({
    required String host,
    required int tlsPort,
    required int wssPort,
    required String clientId,
    required String username,
    required String password,
  }) async {
    _cleanupClient();
    _manualDisconnect = false;

    final cleanHost = AppMqttConfig.sanitizeHost(host);
    final cleanUsername = username.trim();

    _debugLog(
      'connect -> host=$cleanHost port=$tlsPort transport=TCP/TLS '
      'tls=true certValidation=SecurityContext.defaultContext mqtt=3.1.1 '
      'clientId=$clientId usernamePresent=${cleanUsername.isNotEmpty} '
      'passwordPresent=${password.isNotEmpty}',
    );

    final client =
        MqttServerClient.withPort(
            cleanHost,
            clientId,
            tlsPort,
            maxConnectionAttempts: 1,
          )
          ..useWebSocket = false
          ..secure = true
          ..securityContext = SecurityContext.defaultContext
          ..keepAlivePeriod = 30
          ..connectTimeoutPeriod = 6000
          ..connectionTimeout = 8000
          ..autoReconnect = false
          ..logging(on: false);

    client.setProtocolV311();
    client.onDisconnected = () {
      if (!_manualDisconnect && !_disconnectCtrl.isClosed) {
        _disconnectCtrl.add(null);
      }
    };

    client.connectionMessage = buildConnectMessage(
      clientId: clientId,
      username: cleanUsername,
      password: password,
    );
    client.setProtocolV311();

    _client = client;

    try {
      await client.connect();
    } catch (e) {
      final rc = client.connectionStatus?.returnCode;
      _debugLog(
        'connect error -> ${e.runtimeType} returnCode=${rc?.name ?? 'none'}',
      );
      _cleanupClient();
      if (rc == MqttConnectReturnCode.badUsernameOrPassword ||
          rc == MqttConnectReturnCode.notAuthorized) {
        throw StateError(
          'EMQX authentication rejected (${rc!.name}). Verify EMQX Access Control credentials.',
        );
      }
      rethrow;
    }

    final status = client.connectionStatus;
    if (status?.state != MqttConnectionState.connected) {
      final rc = status?.returnCode;
      _debugLog('connect rejected -> returnCode=${rc?.name ?? 'unknown'}');
      _cleanupClient();
      throw StateError('EMQX connection rejected (${rc?.name ?? 'unknown'})');
    }

    _debugLog(
      'CONNACK accepted -> host=$cleanHost port=$tlsPort mqtt=3.1.1 '
      'returnCode=${status?.returnCode?.name ?? 'connectionAccepted'}',
    );

    _updatesSub = client.updates?.listen((messages) {
      for (final msg in messages) {
        final pub = msg.payload;
        if (pub is MqttPublishMessage) {
          final text = MqttPublishPayload.bytesToStringAsString(
            pub.payload.message,
          );
          if (!_messageCtrl.isClosed) {
            _messageCtrl.add(
              IncomingMqttPacket(topic: msg.topic, payload: text),
            );
          }
        }
      }
    });
  }

  @override
  void subscribe(String topic, MqttQos qos) {
    _client?.subscribe(topic, qos);
  }

  @override
  void publishJson(String topic, String jsonPayload, MqttQos qos) {
    final client = _client;
    if (client == null ||
        client.connectionStatus?.state != MqttConnectionState.connected) {
      throw StateError('MQTT client is not connected.');
    }
    final builder = MqttClientPayloadBuilder();
    builder.addUTF8String(jsonPayload);
    client.publishMessage(topic, qos, builder.payload!);
  }

  @override
  void disconnect() {
    _manualDisconnect = true;
    _cleanupClient();
  }

  void _cleanupClient() {
    _updatesSub?.cancel();
    _updatesSub = null;
    try {
      _client?.disconnect();
    } catch (_) {}
    _client = null;
  }

  @override
  void dispose() {
    disconnect();
    _messageCtrl.close();
    _disconnectCtrl.close();
  }
}

MqttTransport createPlatformTransportImpl() => IoMqttTransport();
