import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_energy_meter/data/local/app_database.dart';
import 'package:smart_energy_meter/data/models/meter_telemetry.dart';
import 'package:smart_energy_meter/data/repositories/config_repository.dart';
import 'package:smart_energy_meter/data/repositories/meter_repository.dart';
import 'package:smart_energy_meter/main.dart';
import 'package:smart_energy_meter/services/mqtt/mqtt_service.dart';

import 'mqtt_service_test.dart';

void main() {
  testWidgets(
    'navigates simplified 3-tab UI, renders telemetry, and excludes removed sections',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues({
        'mqtt_host_override': 'f1818101.ala.asia-southeast1.emqxsl.com',
        'mqtt_device_id_override': 'esp32-meter-01',
      });
      final prefs = await SharedPreferences.getInstance();
      final fakeTransport = FakeMqttTransport();
      final mqttService = MqttService(transport: fakeTransport);
      final localStore = InMemoryMeterLocalStore();
      await localStore.insertTelemetry(
        MeterTelemetry.fromJson({
          'device_id': 'esp32-meter-01',
          'voltage': 249.1,
          'current': 0.04,
          'power': 5.30,
          'power_factor': 0.53,
          'energy_kwh': 0.1200,
          'balance': 0.10,
          'price_per_kwh': 12500.0,
          'manual_off': false,
          'relay_state': true,
          'boot_delay_active': false,
          'supply_status': 'on',
        }, receivedAt: DateTime.now().subtract(const Duration(minutes: 5))),
      );
      final credStore = InMemoryCredentialStore();
      await credStore.write('emqx_mqtt_username', 'meter-app');
      await credStore.write('emqx_mqtt_password', 'secret-pass');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            configRepositoryProvider.overrideWithValue(
              ConfigRepository(
                sharedPreferences: prefs,
                secureStorage: credStore,
              ),
            ),
            localStoreProvider.overrideWithValue(localStore),
            mqttServiceProvider.overrideWithValue(mqttService),
          ],
          child: const SmartEnergyApp(),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Simplified 3-tab bottom bar (Home, Analytics, Settings)
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Analytics'), findsWidgets);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Wallet'), findsNothing);
      expect(find.text('Control'), findsNothing);

      // Removed sections must not appear
      expect(find.text('Recent Activity'), findsNothing);
      expect(find.text('Transaction History'), findsNothing);
      expect(find.text('Device & Condition Diagnostics'), findsNothing);
      expect(find.text('EMQX Connection Diagnostics'), findsNothing);

      // Simulate incoming telemetry packet showing manual ON while balance is 0 (relay OFF)
      fakeTransport.simulateIncoming(
        'prepaid-meter/esp32-meter-01/telemetry',
        jsonEncode({
          'device_id': 'esp32-meter-01',
          'voltage': 249.3,
          'current': 0.04,
          'power': 5.38,
          'power_factor': 0.53,
          'energy_kwh': 0.1254,
          'balance': 0.0,
          'price_per_kwh': 12500.0,
          'manual_off': false,
          'relay_state': false,
          'boot_delay_active': false,
          'supply_status': 'no_balance',
        }),
      );

      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Insufficient balance'), findsOneWidget);
      expect(find.text('249.3'), findsOneWidget);
      expect(find.text('40'), findsOneWidget); // 0.04A -> 40 mA
      expect(find.text('5.38'), findsOneWidget);
      expect(find.text('0.53'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('0.1254 kWh'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('0.1254 kWh'), findsOneWidget);

      // Scroll back up to verify Add Credit (+5 EGP) confirmation & ESP32 ack flow
      await tester.scrollUntilVisible(
        find.text('Add Credit (+5 EGP)'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Add Credit (+5 EGP)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Confirm Credit Addition'), findsOneWidget);
      await tester.tap(find.text('Confirm'));
      await tester.pump();

      final sent = jsonDecode(
        fakeTransport.published.last.payload,
      ) as Map<String, dynamic>;
      fakeTransport.simulateIncoming(
        'prepaid-meter/esp32-meter-01/responses',
        jsonEncode({
          'device_id': 'esp32-meter-01',
          'request_id': sent['request_id'],
          'command': 'add_credit',
          'status': 'success',
          'code': 'OK',
          'message': 'Added 5.00 EGP',
          'previous_balance': 0.0,
          'balance': 5.0,
          'manual_off': false,
          'relay_state': true,
          'supply_status': 'on',
        }),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.text('Confirmed: Added 5.00 EGP (Balance: 5.00 EGP)'),
        findsOneWidget,
      );

      // Navigate to Analytics and verify 4-decimal energy formatting and chart axis
      await tester.tap(find.text('Analytics').last);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Energy Analytics'), findsOneWidget);
      expect(find.text('+0.0054 kWh'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is Text && RegExp(r'^\d+\.\d{4}$').hasMatch(w.data ?? ''),
        ),
        findsWidgets,
      );

      await tester.tap(find.text('Settings').last);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('MQTT Connection'), findsOneWidget);
      expect(find.text('English'), findsNothing);
      expect(find.text('العربية'), findsNothing);
      expect(find.text('EMQX Connection Diagnostics'), findsNothing);
      expect(find.text('Recent Diagnostics Log'), findsNothing);
    },
  );
}
