import 'dart:convert';

import 'package:http/http.dart' as http;

class AlertsApi {
  AlertsApi({required this.baseUrl, required this.token});

  final String baseUrl;
  final String token;

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

  Uri _buildUri(String path, [Map<String, String>? query]) {
    final normalized = path.startsWith('/') ? path : '/$path';
    final base = Uri.parse(baseUrl);
    final resolved = base.resolve(normalized);
    return query == null ? resolved : resolved.replace(queryParameters: query);
  }

  Future<List<ActiveAlert>> fetchActiveAlerts() async {
    final uri = _buildUri('/api/alerts/active');
    final response = await http.get(uri, headers: _headers);

    if (response.statusCode == 200) {
      final body = response.body.trim();
      if (body.isEmpty) return const [];
      final decoded = jsonDecode(body);
      final List<dynamic> items = decoded is List ? decoded : (decoded['items'] as List? ?? decoded['data'] as List? ?? []);
      return items
          .whereType<Map<String, dynamic>>()
          .map(ActiveAlert.fromJson)
          .toList();
    }

    if (response.statusCode == 204) return const [];

    throw AlertsApiException('Unable to load active alerts (${response.statusCode})');
  }

  Future<List<AlertHistoryEntry>> fetchHistory({int limit = 50}) async {
    final uri = _buildUri('/api/alerts/history', {
      'limit': limit.toString(),
    });
    final response = await http.get(uri, headers: _headers);

    if (response.statusCode == 200) {
      final body = response.body.trim();
      if (body.isEmpty) return const [];
      final decoded = jsonDecode(body);
      final List<dynamic> items = decoded is List
          ? decoded
          : (decoded['items'] as List? ?? decoded['data'] as List? ?? decoded['alerts'] as List? ?? []);
      return items
          .whereType<Map<String, dynamic>>()
          .map(AlertHistoryEntry.fromJson)
          .toList();
    }

    if (response.statusCode == 204) return const [];

    throw AlertsApiException('Unable to load alerts history (${response.statusCode})');
  }

  Future<SnoozeStatus> fetchSnooze({required SnoozeScope scope, String? deviceId}) async {
    final query = <String, String>{
      'scope': scope.queryValue,
      if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
    };
    final uri = _buildUri('/api/alerts/snooze', query);
    final response = await http.get(uri, headers: _headers);

    if (response.statusCode == 200) {
      return SnoozeStatus.fromPayload(
        scope: scope,
        deviceId: deviceId,
        payload: _decodePayload(response.body),
      );
    }

    if (response.statusCode == 204 || response.statusCode == 404) {
      return SnoozeStatus(scope: scope, deviceId: deviceId, ttlSeconds: 0);
    }

    throw AlertsApiException('Unable to load snooze status (${response.statusCode})');
  }

  Future<SnoozeStatus> setSnooze({
    required SnoozeScope scope,
    required Duration duration,
    String? deviceId,
  }) async {
    final uri = _buildUri('/api/alerts/snooze');
    final payload = {
      'scope': scope.queryValue,
      'minutes': duration.inMinutes,
      if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
    };

    final response = await http.post(
      uri,
      headers: _headers,
      body: jsonEncode(payload),
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return SnoozeStatus.fromPayload(
        scope: scope,
        deviceId: deviceId,
        payload: _decodePayload(response.body),
      );
    }

    throw AlertsApiException('Unable to update snooze (${response.statusCode})');
  }

  Future<SnoozeStatus> clearSnooze({required SnoozeScope scope, String? deviceId}) async {
    final query = <String, String>{
      'scope': scope.queryValue,
      if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
    };
    final uri = _buildUri('/api/alerts/snooze', query);
    final response = await http.delete(uri, headers: _headers);

    if (response.statusCode == 200 || response.statusCode == 204 || response.statusCode == 404) {
      return SnoozeStatus(scope: scope, deviceId: deviceId, ttlSeconds: 0);
    }

    if (response.statusCode == 405) {
      final fallback = await http.post(
        _buildUri('/api/alerts/snooze'),
        headers: _headers,
        body: jsonEncode({
          'scope': scope.queryValue,
          if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
          'minutes': 0,
        }),
      );
      if (fallback.statusCode >= 200 && fallback.statusCode < 300) {
        return SnoozeStatus(scope: scope, deviceId: deviceId, ttlSeconds: 0);
      }
    }

    throw AlertsApiException('Unable to clear snooze (${response.statusCode})');
  }

  dynamic _decodePayload(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    try {
      return jsonDecode(trimmed);
    } catch (_) {
      return null;
    }
  }
}

class AlertsApiException implements Exception {
  AlertsApiException(this.message);
  final String message;

  @override
  String toString() => 'AlertsApiException: $message';
}

class ActiveAlert {
  ActiveAlert({
    required this.deviceId,
    required this.deviceName,
    this.deviceUuid,
    this.locationName,
    this.timestamp,
    this.temperatureF,
    this.humidityPct,
    required this.alertMessages,
    this.thresholds,
    this.raw,
  });

  final String deviceId;
  final String deviceName;
  final String? deviceUuid;
  final String? locationName;
  final DateTime? timestamp;
  final double? temperatureF;
  final double? humidityPct;
  final List<String> alertMessages;
  final AlertThresholds? thresholds;
  final Map<String, dynamic>? raw;

  factory ActiveAlert.fromJson(Map<String, dynamic> json) {
    final thresholdJson = json['thresholds'] as Map<String, dynamic>?;

    return ActiveAlert(
      deviceId: _string(json['device_id'] ?? json['id']) ?? '',
      deviceName: _string(json['device_name'] ?? json['name']) ?? 'Device',
      deviceUuid: _string(json['device_uuid']),
      locationName: _string(json['location_name'] ?? json['location']),
      timestamp: _parseDate(json['timestamp'] ?? json['created_at']),
      temperatureF: _toDouble(json['temperature_f'] ?? json['temperature']),
      humidityPct: _toDouble(json['humidity_pct'] ?? json['humidity']),
      alertMessages: _coerceStringList(json['alerts'] ?? json['messages'] ?? json['reasons']),
      thresholds: thresholdJson == null ? null : AlertThresholds.fromJson(thresholdJson),
      raw: json,
    );
  }
}

class AlertThresholds {
  const AlertThresholds({
    this.temperatureMinF,
    this.temperatureMaxF,
    this.humidityMinPct,
    this.humidityMaxPct,
  });

  final double? temperatureMinF;
  final double? temperatureMaxF;
  final double? humidityMinPct;
  final double? humidityMaxPct;

  factory AlertThresholds.fromJson(Map<String, dynamic> json) {
    double? tempMin;
    double? tempMax;
    final tempBlock = json['temperature_f'] ?? json['temperature'];
    if (tempBlock is Map<String, dynamic>) {
      tempMin = _toDouble(tempBlock['min'] ?? tempBlock['low'] ?? tempBlock['lower']);
      tempMax = _toDouble(tempBlock['max'] ?? tempBlock['high'] ?? tempBlock['upper']);
    }

    double? humidMin;
    double? humidMax;
    final humidBlock = json['humidity_pct'] ?? json['humidity'];
    if (humidBlock is Map<String, dynamic>) {
      humidMin = _toDouble(humidBlock['min'] ?? humidBlock['low'] ?? humidBlock['lower']);
      humidMax = _toDouble(humidBlock['max'] ?? humidBlock['high'] ?? humidBlock['upper']);
    }

    return AlertThresholds(
      temperatureMinF: tempMin,
      temperatureMaxF: tempMax,
      humidityMinPct: humidMin,
      humidityMaxPct: humidMax,
    );
  }
}

class AlertHistoryEntry {
  AlertHistoryEntry({
    required this.id,
    required this.deviceId,
    required this.deviceName,
    required this.message,
    required this.createdAt,
    this.locationName,
    this.severity,
    this.raw,
  });

  final String id;
  final String deviceId;
  final String deviceName;
  final String message;
  final DateTime createdAt;
  final String? locationName;
  final String? severity;
  final Map<String, dynamic>? raw;

  factory AlertHistoryEntry.fromJson(Map<String, dynamic> json) {
    final created = _parseDate(json['created_at'] ?? json['timestamp'] ?? json['time']);
    final message = _string(json['message'] ?? json['alert'] ?? json['description'] ?? json['reason']) ?? 'Alert triggered';

    return AlertHistoryEntry(
      id: _string(json['id'] ?? json['alert_id'] ?? json['uuid'] ?? '') ?? '',
      deviceId: _string(json['device_id'] ?? json['deviceId'] ?? '') ?? '',
      deviceName: _string(json['device_name'] ?? json['deviceName'] ?? json['name']) ?? 'Device',
      locationName: _string(json['location_name'] ?? json['location']),
      message: message,
      severity: _string(json['severity'] ?? json['level']),
      createdAt: created ?? DateTime.now().toUtc(),
      raw: json,
    );
  }
}

class SnoozeStatus {
  const SnoozeStatus({
    required this.scope,
    this.deviceId,
    this.ttlSeconds,
  });

  final SnoozeScope scope;
  final String? deviceId;
  final int? ttlSeconds;

  factory SnoozeStatus.fromPayload({
    required SnoozeScope scope,
    String? deviceId,
    dynamic payload,
  }) {
    final ttl = _coerceTtl(payload);
    return SnoozeStatus(scope: scope, deviceId: deviceId, ttlSeconds: ttl);
  }

  bool get isActive => ttlSeconds != null && ttlSeconds! > 0;

  Duration? get remaining =>
      ttlSeconds == null || ttlSeconds! <= 0 ? null : Duration(seconds: ttlSeconds!);
}

enum SnoozeScope { user, device }

extension SnoozeScopeCodec on SnoozeScope {
  String get queryValue => this == SnoozeScope.user ? 'user' : 'device';
}

double? _toDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value);
    return parsed;
  }
  return null;
}

String? _string(dynamic value) {
  if (value == null) return null;
  if (value is String) return value;
  return value.toString();
}

DateTime? _parseDate(dynamic value) {
  if (value is DateTime) return value.toUtc();
  if (value is String && value.isNotEmpty) {
    try {
      return DateTime.parse(value).toUtc();
    } catch (_) {
      return null;
    }
  }
  if (value is int) {
    try {
      return DateTime.fromMillisecondsSinceEpoch(value * 1000, isUtc: true);
    } catch (_) {
      return null;
    }
  }
  return null;
}

List<String> _coerceStringList(dynamic value) {
  if (value == null) return const [];
  if (value is List) {
    return value
        .map((item) => _string(item))
        .whereType<String>()
        .where((item) => item.trim().isNotEmpty)
        .toList();
  }
  final single = _string(value);
  return single == null || single.trim().isEmpty ? const [] : [single];
}

int? _coerceTtl(dynamic payload) {
  if (payload == null) return null;
  if (payload is num) return payload.toInt();
  if (payload is Map<String, dynamic>) {
    const keys = [
      'ttl_seconds',
      'ttl',
      'seconds',
      'remaining_seconds',
      'remaining',
      'ttlSeconds',
      'expires_in',
    ];
    for (final key in keys) {
      final value = payload[key];
      if (value is num) return value.toInt();
      if (value is String) {
        final parsed = int.tryParse(value);
        if (parsed != null) return parsed;
      }
    }
  }
  return null;
}
