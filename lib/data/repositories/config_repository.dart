import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/app_env_config.dart';
import '../../core/constants/meter_constants.dart';

@immutable
class AppPreferencesState {
  const AppPreferencesState({
    required this.mqttConfig,
    required this.clientId,
    required this.themeMode,
    required this.hasStoredOverrides,
  });

  final AppMqttConfig mqttConfig;
  final String clientId;
  final ThemeMode themeMode;
  final bool hasStoredOverrides;

  AppPreferencesState copyWith({
    AppMqttConfig? mqttConfig,
    String? clientId,
    ThemeMode? themeMode,
    bool? hasStoredOverrides,
  }) {
    return AppPreferencesState(
      mqttConfig: mqttConfig ?? this.mqttConfig,
      clientId: clientId ?? this.clientId,
      themeMode: themeMode ?? this.themeMode,
      hasStoredOverrides: hasStoredOverrides ?? this.hasStoredOverrides,
    );
  }
}

/// Abstraction over secure key-value storage so tests do not require native keystore plugins.
abstract class SecureCredentialStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureCredentialStore implements SecureCredentialStore {
  const FlutterSecureCredentialStore([
    this._storage = const FlutterSecureStorage(),
  ]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class InMemoryCredentialStore implements SecureCredentialStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);
}

/// Persists non-sensitive preferences in [SharedPreferences] and MQTT credentials
/// strictly in [SecureCredentialStore] (never exposed in logs or UI plaintext).
class ConfigRepository {
  ConfigRepository({
    SharedPreferences? sharedPreferences,
    SecureCredentialStore? secureStorage,
  }) : _prefs = sharedPreferences,
       _secureStorage = secureStorage ?? const FlutterSecureCredentialStore();

  SharedPreferences? _prefs;
  final SecureCredentialStore _secureStorage;

  static const String _keyClientId = 'mqtt_installation_client_id';
  static const String _keyHost = 'mqtt_host_override';
  static const String _keyTlsPort = 'mqtt_tls_port_override';
  static const String _keyWssPort = 'mqtt_wss_port_override';
  static const String _keyDeviceId = 'mqtt_device_id_override';
  static const String _keyStaleSec = 'mqtt_stale_seconds';
  static const String _keyThemeMode = 'app_theme_mode';

  static const String _secKeyUsername = 'emqx_mqtt_username';
  static const String _secKeyPassword = 'emqx_mqtt_password';

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  Future<AppPreferencesState> load() async {
    await EnvLoader.ensureLoaded();
    final base = EnvLoader.fromEnvOnly();
    final prefs = await _getPrefs();

    var clientId = prefs.getString(_keyClientId);
    if (clientId == null || clientId.isEmpty) {
      clientId = 'smartmeter-app-${const Uuid().v4().substring(0, 8)}';
      await prefs.setString(_keyClientId, clientId);
    }

    String? secureUser;
    String? securePass;
    try {
      secureUser = await _secureStorage.read(_secKeyUsername);
      securePass = await _secureStorage.read(_secKeyPassword);
    } catch (_) {
      // Safe fallback in unit tests or unsupported desktop keychains
    }

    final hostOverride = prefs.getString(_keyHost);
    final tlsOverride = prefs.getInt(_keyTlsPort);
    final wssOverride = prefs.getInt(_keyWssPort);
    final deviceOverride = prefs.getString(_keyDeviceId);
    final staleOverride = prefs.getInt(_keyStaleSec);

    final hasOverrides =
        (hostOverride != null && hostOverride.isNotEmpty) ||
        (deviceOverride != null && deviceOverride.isNotEmpty) ||
        (secureUser != null && secureUser.isNotEmpty);

    final config = base.copyWith(
      host: (hostOverride != null && hostOverride.isNotEmpty)
          ? AppMqttConfig.sanitizeHost(hostOverride)
          : base.host,
      tlsPort: tlsOverride ?? base.tlsPort,
      wssPort: wssOverride ?? base.wssPort,
      deviceId: (deviceOverride != null && deviceOverride.isNotEmpty)
          ? deviceOverride
          : base.deviceId,
      username: (secureUser != null && secureUser.isNotEmpty)
          ? secureUser
          : base.username,
      password: (securePass != null && securePass.isNotEmpty)
          ? securePass
          : base.password,
      staleSeconds: staleOverride ?? base.staleSeconds,
    );

    final themeRaw = prefs.getString(_keyThemeMode);
    final themeMode = switch (themeRaw) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };

    return AppPreferencesState(
      mqttConfig: config,
      clientId: clientId,
      themeMode: themeMode,
      hasStoredOverrides: hasOverrides,
    );
  }

  Future<void> saveConnectionSettings({
    required String host,
    required int tlsPort,
    required int wssPort,
    required String deviceId,
    String? username,
    String? password,
    int staleSeconds = MeterConstants.defaultStaleSeconds,
  }) async {
    final prefs = await _getPrefs();
    await prefs.setString(_keyHost, AppMqttConfig.sanitizeHost(host));
    await prefs.setInt(_keyTlsPort, tlsPort);
    await prefs.setInt(_keyWssPort, wssPort);
    await prefs.setString(_keyDeviceId, deviceId.trim());
    await prefs.setInt(_keyStaleSec, staleSeconds);

    try {
      if (username != null && username.trim().isNotEmpty) {
        await _secureStorage.write(_secKeyUsername, username.trim());
      }
      if (password != null && password.isNotEmpty) {
        await _secureStorage.write(_secKeyPassword, password);
      }
    } catch (_) {}
  }

  Future<void> clearStoredCredentials() async {
    final prefs = await _getPrefs();
    await prefs.remove(_keyHost);
    await prefs.remove(_keyTlsPort);
    await prefs.remove(_keyWssPort);
    await prefs.remove(_keyDeviceId);
    await prefs.remove(_keyStaleSec);
    try {
      await _secureStorage.delete(_secKeyUsername);
      await _secureStorage.delete(_secKeyPassword);
    } catch (_) {}
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    final prefs = await _getPrefs();
    await prefs.setString(_keyThemeMode, mode.name);
  }
}
