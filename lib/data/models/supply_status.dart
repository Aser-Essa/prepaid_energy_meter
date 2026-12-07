/// Authoritative supply states reported by the ESP32 meter firmware.
enum SupplyStatus {
  on,
  manualOff,
  noBalance,
  starting,
  relayOff,
  offline,
  unknown;

  static SupplyStatus fromWire(
    String? raw, {
    bool? manualOff,
    double? balance,
    bool? relayState,
    bool? bootDelay,
  }) {
    switch (raw?.trim().toLowerCase()) {
      case 'on':
        return SupplyStatus.on;
      case 'manual_off':
        return SupplyStatus.manualOff;
      case 'no_balance':
        return SupplyStatus.noBalance;
      case 'starting':
        return SupplyStatus.starting;
      case 'relay_off':
        return SupplyStatus.relayOff;
      case 'offline':
        return SupplyStatus.offline;
    }

    if (manualOff == true) return SupplyStatus.manualOff;
    if (balance != null && balance <= 0.0) return SupplyStatus.noBalance;
    if (bootDelay == true) return SupplyStatus.starting;
    if (relayState == true) return SupplyStatus.on;
    if (relayState == false) return SupplyStatus.relayOff;
    return SupplyStatus.unknown;
  }

  String get headline {
    switch (this) {
      case SupplyStatus.on:
        return 'Electricity is ON';
      case SupplyStatus.manualOff:
        return 'Manually switched OFF';
      case SupplyStatus.noBalance:
        return 'Insufficient balance';
      case SupplyStatus.starting:
        return 'Waiting for device startup';
      case SupplyStatus.relayOff:
        return 'Relay is OFF';
      case SupplyStatus.offline:
        return 'Device is offline';
      case SupplyStatus.unknown:
        return 'Waiting for meter status';
    }
  }

  String get explanation {
    switch (this) {
      case SupplyStatus.on:
        return 'Relay closed and actively metering load.';
      case SupplyStatus.manualOff:
        return 'User manual power preference is OFF. Turn ON to resume supply.';
      case SupplyStatus.noBalance:
        return 'Prepaid balance reached 0.00 EGP. ESP32 disconnected the relay automatically.';
      case SupplyStatus.starting:
        return 'ESP32 enforces a 5-second safety delay before energizing the relay.';
      case SupplyStatus.relayOff:
        return 'Physical relay is open.';
      case SupplyStatus.offline:
        return 'ESP32 is disconnected from the MQTT broker. Local offline metering remains active.';
      case SupplyStatus.unknown:
        return 'No live supply status received yet.';
    }
  }
}
