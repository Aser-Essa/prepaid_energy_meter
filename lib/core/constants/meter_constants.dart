/// Domain constants aligned with ESP32 prepaid meter firmware (`esp32_old_firmware.ino` / `esp32_mqtt_meter.ino`).
abstract final class MeterConstants {
  static const String appName = 'Smart Energy';
  static const String defaultDeviceName = 'ESP32 Energy Meter';
  static const String defaultDeviceId = 'esp32-meter-01';
  static const String currency = 'EGP';
  static const String appVersion = '1.0.0';

  // EMQX Cloud Serverless defaults (non-secret connection coordinates)
  static const String defaultMqttHost =
      'f1818101.ala.asia-southeast1.emqxsl.com';
  static const int defaultMqttTlsPort = 8883;
  static const int defaultMqttWssPort = 8084;

  // Firmware billing & safety constants preserved from ESP32 code
  static const double firmwarePricePerKwh = 12500.0;
  static const double quickTopUpAmount = 5.0;
  static const double maxCreditPerRequest = 1000.0;
  static const double lowBalanceThreshold = 2.0;
  static const int relayBootDelayMs = 5000;

  // Sensor cutoff thresholds from ESP32 updateSensors()
  static const double voltageNoiseCutoff = 20.0;
  static const double currentNoiseCutoff = 0.02;

  // App timing & operational thresholds
  static const int defaultStaleSeconds = 15;
  static const int defaultCommandTimeoutSeconds = 10;
  static const int maxReconnectDelaySeconds = 60;
  static const int initialReconnectDelaySeconds = 2;

  // Predefined quick wallet credit chips
  static const List<double> presetCreditAmounts = [5, 10, 20, 50, 100];

  // Placeholder values used to detect unconfigured .env entries
  static const Set<String> placeholderTokens = {
    '',
    'your_emqx_app_username',
    'your_emqx_app_password',
    'changeme',
    'replace_me',
  };
}
