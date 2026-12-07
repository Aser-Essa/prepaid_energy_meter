import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:mqtt_client/mqtt_client.dart';

import '../../core/config/app_env_config.dart';
import 'mqtt_transport.dart';

class WebMqttTransport implements MqttTransport {
  MqttBrowserClient? _client;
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
    final url = 'wss://$cleanHost:$wssPort/mqtt';

    _debugLog(
      'connect -> host=$cleanHost port=$wssPort transport=WSS tls=true '
      'mqtt=3.1.1 clientId=$clientId usernamePresent=${cleanUsername.isNotEmpty} '
      'passwordPresent=${password.isNotEmpty}',
    );

    final client =
        MqttBrowserClient.withPort(
            url,
            clientId,
            wssPort,
            maxConnectionAttempts: 1,
          )
          ..websocketProtocols = MqttClientConstants.protocolsSingleDefault
          ..keepAlivePeriod = 30
          ..connectTimeoutPeriod = 6000
          ..autoReconnect = false
          ..logging(on: false);

    client.setProtocolV311();
    client.onDisconnected = () {
      if (!_manualDisconnect && !_disconnectCtrl.isClosed) {
        _disconnectCtrl.add(null);
      }
    };

    client.connectionMessage = MqttConnectMessage()
        .withClientIdentifier(clientId)
        .withProtocolName(MqttClientConstants.mqttV311ProtocolName)
        .withProtocolVersion(MqttClientConstants.mqttV311ProtocolVersion)
        .authenticateAs(cleanUsername, password)
        .startClean();
    client.setProtocolV311();

    _client = client;

    try {
      await client.connect();
    } catch (e) {
      final rc = client.connectionStatus?.returnCode;
      _debugLog(
        'WSS connect error -> ${e.runtimeType} returnCode=${rc?.name ?? 'none'}',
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

    if (client.connectionStatus?.state != MqttConnectionState.connected) {
      final code = client.connectionStatus?.returnCode;
      _cleanupClient();
      throw StateError(
        'EMQX WSS connection rejected (${code?.name ?? 'unknown'})',
      );
    }

    _debugLog(
      'WSS CONNACK accepted -> host=$cleanHost port=$wssPort mqtt=3.1.1',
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
      throw StateError('MQTT WebSocket client is not connected.');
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

MqttTransport createPlatformTransportImpl() => WebMqttTransport();
