import 'package:flutter/foundation.dart';

import '../../core/constants/meter_constants.dart';
import 'meter_telemetry.dart';
import 'supply_status.dart';

enum MeterCommandType {
  setPower,
  addCredit,
  resetBalance,
  getStatus;

  String get wireName {
    switch (this) {
      case MeterCommandType.setPower:
        return 'set_power';
      case MeterCommandType.addCredit:
        return 'add_credit';
      case MeterCommandType.resetBalance:
        return 'reset_balance';
      case MeterCommandType.getStatus:
        return 'get_status';
    }
  }

  static MeterCommandType? fromWire(String? wire) {
    switch (wire?.trim().toLowerCase()) {
      case 'set_power':
        return MeterCommandType.setPower;
      case 'add_credit':
        return MeterCommandType.addCredit;
      case 'reset_balance':
        return MeterCommandType.resetBalance;
      case 'get_status':
      case 'ping':
        return MeterCommandType.getStatus;
      default:
        return null;
    }
  }
}

@immutable
class MeterCommand {
  const MeterCommand({
    required this.requestId,
    required this.deviceId,
    required this.type,
    required this.createdAt,
    this.powerValue,
    this.creditAmount,
    this.confirm,
  });

  final String requestId;
  final String deviceId;
  final MeterCommandType type;
  final bool? powerValue;
  final double? creditAmount;
  final bool? confirm;
  final DateTime createdAt;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'device_id': deviceId,
      'message_type': 'command',
      'command': type.wireName,
      'request_id': requestId,
      'timestamp': createdAt.toUtc().toIso8601String(),
    };

    if (powerValue != null) {
      map['value'] = powerValue;
    }
    if (creditAmount != null) {
      map['amount'] = double.parse(creditAmount!.toStringAsFixed(2));
    }
    if (confirm != null) {
      map['confirm'] = confirm;
    }

    return map;
  }
}

@immutable
class CommandResponse {
  const CommandResponse({
    required this.deviceId,
    required this.requestId,
    required this.command,
    required this.isSuccess,
    required this.code,
    required this.message,
    required this.balance,
    required this.manualOff,
    required this.relayState,
    required this.bootDelayActive,
    required this.supplyStatus,
    required this.duplicate,
    required this.timestamp,
    this.previousBalance,
  });

  final String deviceId;
  final String requestId;
  final String command;
  final bool isSuccess;
  final String code;
  final String message;
  final double? previousBalance;
  final double balance;
  final bool manualOff;
  final bool relayState;
  final bool bootDelayActive;
  final SupplyStatus supplyStatus;
  final bool duplicate;
  final DateTime timestamp;

  factory CommandResponse.fromJson(
    Map<String, dynamic> json, {
    String fallbackDeviceId = MeterConstants.defaultDeviceId,
    DateTime? receivedAt,
  }) {
    final requestId = json['request_id'] as String?;
    final status = (json['status'] as String?)?.trim().toLowerCase();
    if (requestId == null || requestId.trim().isEmpty || status == null) {
      throw const FormatException(
        'Response payload missing request_id or status',
      );
    }

    final balance = parseFiniteDouble(json['balance']) ?? 0.0;
    final previousBalance = parseFiniteDouble(json['previous_balance']);
    final manualOff = parseBool(json['manual_off']) ?? false;
    final relayState = parseBool(json['relay_state']) ?? false;
    final bootDelay = parseBool(json['boot_delay_active']) ?? false;
    final duplicate = parseBool(json['duplicate']) ?? false;
    final now = receivedAt ?? DateTime.now();

    return CommandResponse(
      deviceId: (json['device_id'] as String?)?.trim().isNotEmpty == true
          ? (json['device_id'] as String).trim()
          : fallbackDeviceId,
      requestId: requestId.trim(),
      command: (json['command'] as String?) ?? '',
      isSuccess: status == 'success' || status == 'ok',
      code: (json['code'] as String?) ?? (status == 'success' ? 'OK' : 'ERROR'),
      message: (json['message'] as String?) ?? 'Command processed',
      previousBalance: previousBalance,
      balance: balance,
      manualOff: manualOff,
      relayState: relayState,
      bootDelayActive: bootDelay,
      supplyStatus: SupplyStatus.fromWire(
        json['supply_status'] as String?,
        manualOff: manualOff,
        balance: balance,
        relayState: relayState,
        bootDelay: bootDelay,
      ),
      duplicate: duplicate,
      timestamp: parseIsoTimestamp(json['timestamp']) ?? now,
    );
  }
}

enum CommandExecutionStatus { idle, pending, succeeded, failed, timedOut }

@immutable
class CommandExecutionState {
  const CommandExecutionState({
    required this.status,
    this.requestId,
    this.commandType,
    this.message,
    this.sentAt,
    this.completedAt,
    this.response,
  });

  const CommandExecutionState.idle()
    : status = CommandExecutionStatus.idle,
      requestId = null,
      commandType = null,
      message = null,
      sentAt = null,
      completedAt = null,
      response = null;

  final CommandExecutionStatus status;
  final String? requestId;
  final MeterCommandType? commandType;
  final String? message;
  final DateTime? sentAt;
  final DateTime? completedAt;
  final CommandResponse? response;

  bool get isPending => status == CommandExecutionStatus.pending;
}
