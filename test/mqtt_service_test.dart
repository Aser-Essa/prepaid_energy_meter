import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:smart_energy_meter/core/config/app_env_config.dart';
import 'package:smart_energy_meter/data/models/meter_command.dart';
import 'package:smart_energy_meter/services/mqtt/mqtt_connection_state.dart';
import 'package:smart_energy_meter/services/mqtt/mqtt_service.dart';
import 'package:smart_energy_meter/services/mqtt/mqtt_transport.dart';
import 'package:smart_energy_meter/services/mqtt/mqtt_transport_io.dart';

class FakeMqttTransport implements MqttTransport {
  final StreamController<IncomingMqttPacket> _msgCtrl =
      StreamController<IncomingMqttPacket>.broadcast();
  final StreamController<void> _discCtrl = StreamController<void>.broadcast();

  bool connected = false;
  final List<String> subscribedTopics = [];
  final List<({String topic, String payload, MqttQos qos})> published = [];
  bool failNextConnect = false;

  @override
  Stream<IncomingMqttPacket> get incomingMessages => _msgCtrl.stream;

  @override
  Stream<void> get onDisconnected => _discCtrl.stream;

  @override
  bool get isConnected => connected;

  @override
  Future<void> connect({
    required String host,
    required int tlsPort,
    required int wssPort,
    required String clientId,
    required String username,
    required String password,
  }) async {
    if (failNextConnect) {
      failNextConnect = false;
      throw StateError('Simulated auth failure for secret $password');
    }
    connected = true;
  }

  @override
  void subscribe(String topic, MqttQos qos) {
    subscribedTopics.add(topic);
  }

  @override
  void publishJson(String topic, String jsonPayload, MqttQos qos) {
    published.add((topic: topic, payload: jsonPayload, qos: qos));
  }

  void simulateIncoming(String topic, String payload) {
    _msgCtrl.add(IncomingMqttPacket(topic: topic, payload: payload));
  }

  void simulateUnexpectedDisconnect() {
    connected = false;
    _discCtrl.add(null);
  }

  @override
  void disconnect() {
    connected = false;
  }

  @override
  void dispose() {
    _msgCtrl.close();
    _discCtrl.close();
  }
}

void main() {
  const validConfig = AppMqttConfig(
    host: 'f1818101.ala.asia-southeast1.emqxsl.com',
    tlsPort: 8883,
    wssPort: 8084,
    username: 'app-user',
    password: 'super-secret-password',
    deviceId: 'esp32-meter-01',
    staleSeconds: 15,
    commandTimeoutSeconds: 1,
  );

  test(
    'stays unconfigured when credentials are empty or placeholders',
    () async {
      final transport = FakeMqttTransport();
      final service = MqttService(transport: transport);
      addTearDown(service.dispose);

      await service.configureAndConnect(
        config: validConfig.copyWith(username: 'your_emqx_app_username'),
        clientId: 'client-1',
      );

      expect(
        service.currentConnectionInfo.status,
        MqttConnectionStatus.unconfigured,
      );
      expect(transport.isConnected, false);
    },
  );

  test(
    'connects, subscribes to device topics, and masks passwords on error',
    () async {
      final transport = FakeMqttTransport()..failNextConnect = true;
      final service = MqttService(transport: transport);
      addTearDown(service.dispose);

      await service.configureAndConnect(
        config: validConfig,
        clientId: 'client-1',
      );

      expect(service.currentConnectionInfo.status, MqttConnectionStatus.error);
      expect(
        service.currentConnectionInfo.lastError!.contains(
          'super-secret-password',
        ),
        false,
      );

      await service.reconnectNow();
      expect(
        service.currentConnectionInfo.status,
        MqttConnectionStatus.connected,
      );
      expect(
        transport.subscribedTopics,
        containsAll([
          validConfig.telemetryTopic,
          validConfig.statusTopic,
          validConfig.responsesTopic,
        ]),
      );
    },
  );

  test('ignores malformed payloads safely without crashing streams', () async {
    final transport = FakeMqttTransport();
    final service = MqttService(transport: transport);
    addTearDown(service.dispose);

    await service.configureAndConnect(
      config: validConfig,
      clientId: 'client-1',
    );

    transport.simulateIncoming(validConfig.telemetryTopic, '{not valid json');
    transport.simulateIncoming(validConfig.telemetryTopic, '{"voltage": 220}');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(
      service.currentConnectionInfo.status,
      MqttConnectionStatus.connected,
    );
  });

  test(
    'correlates command request_id with ESP32 response and prevents duplicates',
    () async {
      final transport = FakeMqttTransport();
      final service = MqttService(transport: transport);
      addTearDown(service.dispose);

      await service.configureAndConnect(
        config: validConfig,
        clientId: 'client-1',
      );

      final future = service.sendCommand(
        type: MeterCommandType.addCredit,
        creditAmount: 5.0,
      );

      expect(
        () => service.sendCommand(
          type: MeterCommandType.addCredit,
          creditAmount: 5.0,
        ),
        throwsA(isA<MqttDuplicateCommandException>()),
      );

      final sentJson = jsonDecode(
        transport.published.single.payload,
      ) as Map<String, dynamic>;
      final reqId = sentJson['request_id'] as String;

      transport.simulateIncoming(
        validConfig.responsesTopic,
        jsonEncode({
          'device_id': 'esp32-meter-01',
          'request_id': reqId,
          'command': 'add_credit',
          'status': 'success',
          'code': 'OK',
          'message': 'Added 5.00 EGP',
          'previous_balance': 4.75,
          'balance': 9.75,
          'manual_off': false,
          'relay_state': true,
          'supply_status': 'on',
        }),
      );

      final response = await future;
      expect(response.isSuccess, true);
      expect(response.balance, 9.75);
    },
  );

  test('times out command when ESP32 does not acknowledge', () async {
    final transport = FakeMqttTransport();
    final service = MqttService(transport: transport);
    addTearDown(service.dispose);

    await service.configureAndConnect(
      config: validConfig,
      clientId: 'client-1',
    );

    await expectLater(
      service.sendCommand(type: MeterCommandType.setPower, powerValue: false),
      throwsA(isA<MqttCommandTimeoutException>()),
    );
  });

  test(
    'unexpected disconnect marks state reconnecting and fails pending commands',
    () async {
      final transport = FakeMqttTransport();
      final service = MqttService(transport: transport);
      addTearDown(service.dispose);

      await service.configureAndConnect(
        config: validConfig,
        clientId: 'client-1',
      );

      final cmdFuture = service.sendCommand(
        type: MeterCommandType.setPower,
        powerValue: true,
      );
      transport.simulateUnexpectedDisconnect();

      await expectLater(cmdFuture, throwsStateError);
      expect(
        service.currentConnectionInfo.status,
        MqttConnectionStatus.reconnecting,
      );
    },
  );

  test('IoMqttTransport builds spec-compliant MQTT 3.1.1 CONNECT flags (WillFlag=0, WillQoS=0)', () {
    final msg = IoMqttTransport.buildConnectMessage(
      clientId: 'smartmeter-app-1234abcd',
      username: 'emqx-user',
      password: 'emqx-password',
    );

    final header = msg.variableHeader!;
    final flags = header.connectFlags;

    expect(header.protocolName, 'MQTT');
    expect(header.protocolVersion, 4);
    expect(flags.cleanStart, true);
    expect(flags.willFlag, false);
    expect(flags.willQos, MqttQos.atMostOnce);
    expect(flags.willRetain, false);
    expect(flags.usernameFlag, true);
    expect(flags.passwordFlag, true);
    expect(flags.connectFlagByte(), 0xC2);
  });

  test('sanitizes broker hostnames and detects management API endpoints', () {
    expect(
      AppMqttConfig.sanitizeHost(
        'mqtts://f1818101.ala.asia-southeast1.emqxsl.com:8883/mqtt',
      ),
      'f1818101.ala.asia-southeast1.emqxsl.com',
    );
    expect(
      AppMqttConfig.sanitizeHost('https://example.emqxsl.com:8443/api/v5'),
      'example.emqxsl.com',
    );

    final apiCfg = validConfig.copyWith(
      host: 'api.f1818101.ala.asia-southeast1.emqxsl.com',
      tlsPort: 8443,
    );
    expect(apiCfg.looksLikeManagementApi, true);
    expect(validConfig.looksLikeManagementApi, false);
  });

  test(
    'rejects management API endpoints before attempting MQTT socket connect',
    () async {
      final transport = FakeMqttTransport();
      final service = MqttService(transport: transport);
      addTearDown(service.dispose);

      await service.configureAndConnect(
        config: validConfig.copyWith(tlsPort: 8443),
        clientId: 'client-1',
      );

      expect(service.currentConnectionInfo.status, MqttConnectionStatus.error);
      expect(transport.isConnected, false);
    },
  );
}
