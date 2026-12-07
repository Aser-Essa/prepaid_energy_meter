import 'mqtt_transport.dart';

MqttTransport createPlatformTransportImpl() {
  throw UnsupportedError('No MQTT transport implementation for this platform.');
}
