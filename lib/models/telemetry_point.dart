import 'package:flutter/material.dart';

enum TelemetryStatus { ok, alert }

extension TelemetryStatusLabel on TelemetryStatus {
  String get label => this == TelemetryStatus.ok ? 'Within' : 'Alert';
}

class TelemetryPoint {
  TelemetryPoint({
    required this.timestamp,
    required this.temperatureC,
    required this.status,
  });

  final DateTime timestamp;
  final double temperatureC;
  final TelemetryStatus status;

  double get temperatureF => (temperatureC * 9 / 5) + 32;
}
