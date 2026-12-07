import 'dart:async';

import 'package:mqtt_client/mqtt_client.dart';

import 'mqtt_transport_stub.dart'
    if (dart.library.io) 'mqtt_transport_io.dart'
    if (dart.library.js_interop) 'mqtt_transport_web.dart';

class IncomingMqttPacket {
  const IncomingMqttPacket({required this.topic, required this.payload});

  final String topic;
  final String payload;
}

/// Abstract transport allowing production EMQX TLS/WSS connections and deterministic
/// unit tests without live network sockets.
abstract class MqttTransport {
  Stream<IncomingMqttPacket> get incomingMessages;
  Stream<void> get onDisconnected;
  bool get isConnected;

  Future<void> connect({
    required String host,
    required int tlsPort,
    required int wssPort,
    required String clientId,
    required String username,
    required String password,
  });

  void subscribe(String topic, MqttQos qos);
  void publishJson(String topic, String jsonPayload, MqttQos qos);
  void disconnect();
  void dispose();
}

MqttTransport createPlatformMqttTransport() => createPlatformTransportImpl();
