import 'dart:convert';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:winwin_labs_app/screens/equipment_detail_screen.dart';
import 'package:winwin_labs_app/services/api_client.dart';
import 'package:winwin_labs_app/widgets/app_bottom_nav.dart';

class SensorsScreen extends StatefulWidget {
  const SensorsScreen({super.key, this.initialDevices = const []});

  final List<Map<String, dynamic>> initialDevices;

  @override
  State<SensorsScreen> createState() => _SensorsScreenState();
}

class _SensorsScreenState extends State<SensorsScreen> {
  late List<Map<String, dynamic>> _devices = List<Map<String, dynamic>>.from(widget.initialDevices);
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final api = ApiClient();
      final response = await api.get('/api/devices/latest');
      final List<dynamic> decoded = jsonDecode(response.body) as List<dynamic>;
      final List<Map<String, dynamic>> mapped = decoded
          .whereType<Map<String, dynamic>>()
          .map<Map<String, dynamic>>((raw) {
        final dynamic pkValue = raw['id'] ?? raw['device_pk'];
        final dynamic hardwareValue = raw['device_id'];
        final String devicePk = pkValue == null ? '' : pkValue.toString();
        final String deviceId = hardwareValue == null ? '' : hardwareValue.toString();
        final deviceName = raw['device_name'] as String? ?? 'Device';
        final locationName = raw['location_name'] as String? ?? '-';
        final minTemp = (raw['min_temp'] as num?)?.toDouble();
        final maxTemp = (raw['max_temp'] as num?)?.toDouble();
        final minHumidity = (raw['humid_low'] as num?)?.toDouble();
        final maxHumidity = (raw['humid_high'] as num?)?.toDouble();
        final unit = (raw['unit'] as String?)?.toUpperCase() ?? 'C';
        final live = raw['live_data'] as Map<String, dynamic>?;
        final temp = (live?['temperature'] as num?)?.toDouble();
        final humidity = (live?['humidity'] as num?)?.toDouble();
        final ts = live?['timestamp'] as String?;

        final now = DateTime.now().toUtc();
        Duration? diff;
        if (ts != null) {
          try {
            diff = now.difference(DateTime.parse(ts).toUtc());
          } catch (_) {}
        }
        final updated = diff == null
            ? '-'
            : diff.inMinutes < 1
                ? 'just now'
                : '${diff.inMinutes} min ago';

        String status = raw['status'] as String? ?? 'Normal';
        if (temp != null && minTemp != null && maxTemp != null) {
          if (temp < minTemp || temp > maxTemp) {
            status = 'Out of range';
          }
        }

        return {
          'devicePk': devicePk,
          'deviceId': deviceId,
          'name': deviceName,
          'location': locationName,
          'currentTemp': temp,
          'humidity': humidity,
          'minTemp': minTemp,
          'maxTemp': maxTemp,
          'minHumidity': minHumidity,
          'maxHumidity': maxHumidity,
          'unit': unit,
          'status': status,
          'updated': updated,
        };
      }).toList();

      if (!mounted) return;
      setState(() => _devices = mapped);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Unable to load sensors right now');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> devices = _devices;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FF),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Color(0xFF111827)),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'My sensors',
          style: TextStyle(
            color: Color(0xFF111827),
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pushNamed(context, '/add-equipment'),
            icon: const Icon(Icons.add_circle_outline_rounded),
            label: const Text('Add sensor'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF2563EB),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: AppBottomNav(
        activeIndex: 1,
        onSelect: (index) {
          if (index == 0) {
            Navigator.of(context).maybePop();
          } else if (index == 2) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Profile coming soon.')),
            );
          }
        },
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _ErrorBanner(message: _error!, onRetry: _refresh),
              ),
            if (_loading && devices.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 120),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (devices.isEmpty)
              const _EmptyState()
            else
              ...devices.map((device) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _SensorListTile(
                      data: device,
                      onTap: () => _openSensorDetail(device),
                    ),
                  )),
          ],
        ),
      ),
    );
  }

  void _openSensorDetail(Map<String, dynamic> data) {
    final String devicePk = data['devicePk'] as String? ?? '';
    final String deviceId = data['deviceId'] as String? ?? '';
    final String name = data['name'] as String? ?? 'Device';
    final String location = data['location'] as String? ?? '-';
    final double currentTemp = (data['currentTemp'] as num?)?.toDouble() ?? 0;
    final double targetTemp = ((data['minTemp'] as num?)?.toDouble() ?? currentTemp + ((data['maxTemp'] as num?)?.toDouble() ?? currentTemp)) / 2;
    final double? minTemp = (data['minTemp'] as num?)?.toDouble();
    final double? maxTemp = (data['maxTemp'] as num?)?.toDouble();
    final double? currentHumidity = (data['humidity'] as num?)?.toDouble();
    final double? minHumidity = (data['minHumidity'] as num?)?.toDouble();
    final double? maxHumidity = (data['maxHumidity'] as num?)?.toDouble();
    final String unit = data['unit'] as String? ?? 'C';
    final String updated = data['updated'] as String? ?? '-';

    final List<FlSpot> detailTrend = _generateDetailTrend(currentTemp, targetTemp);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => EquipmentDetailScreen(
          devicePk: devicePk,
          deviceId: deviceId,
          equipmentName: name,
          location: location,
          currentTemp: currentTemp,
          currentHumidity: currentHumidity,
          targetTemp: targetTemp,
          status: data['status'] as String? ?? 'Normal',
          updatedTime: updated,
          chartData: detailTrend,
          minThreshold: minTemp,
          maxThreshold: maxTemp,
          minHumidity: minHumidity,
          maxHumidity: maxHumidity,
          unit: unit,
        ),
      ),
    );
  }

  List<FlSpot> _generateDetailTrend(double current, double target) {
    final double baseline = target == 0 ? current : target;
    final double amplitude = ((current - target).abs() + 0.6).clamp(0.6, 6.0).toDouble();
    return List.generate(12, (index) {
      final double progress = index / 11;
      if (index == 11) {
        return FlSpot(index.toDouble(), current);
      }
      final double wave = math.sin(progress * math.pi * 1.8) * amplitude;
      return FlSpot(index.toDouble(), baseline + wave);
    });
  }
}

class _SensorListTile extends StatelessWidget {
  const _SensorListTile({required this.data, required this.onTap});

  final Map<String, dynamic> data;
  final VoidCallback onTap;

  bool get _isAlert => (data['status'] as String? ?? '').toLowerCase().contains('out');

  @override
  Widget build(BuildContext context) {
    final double? temp = (data['currentTemp'] as num?)?.toDouble();
    final double? humidity = (data['humidity'] as num?)?.toDouble();
    final String updated = data['updated'] as String? ?? '-';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _isAlert ? const Color(0xFFFFC9C9) : Colors.transparent),
            boxShadow: const [
              BoxShadow(
                color: Color(0x15000000),
                blurRadius: 18,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          data['name'] as String? ?? 'Device',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF111827),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          data['location'] as String? ?? '-',
                          style: const TextStyle(color: Color(0xFF6B7280)),
                        ),
                      ],
                    ),
                  ),
                  _StatusPill(label: data['status'] as String? ?? 'Normal', alert: _isAlert),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _MetricColumn(
                    label: 'Temperature',
                    value: temp == null ? '—' : '${((temp * 9 / 5) + 32).round()}°F',
                    alert: _isAlert,
                  ),
                  const SizedBox(width: 24),
                  _MetricColumn(
                    label: 'Humidity',
                    value: humidity == null ? '—' : '${humidity.toStringAsFixed(1)}%',
                    alert: humidity != null && (humidity < 20 || humidity > 80),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.schedule_rounded, size: 16, color: Color(0xFF94A3B8)),
                  const SizedBox(width: 6),
                  Text(
                    updated,
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.alert});

  final String label;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final Color textColor = alert ? const Color(0xFFB91C1C) : const Color(0xFF047857);
    final Color background = alert ? const Color(0xFFFFE4E6) : const Color(0xFFE6F7ED);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: textColor,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _MetricColumn extends StatelessWidget {
  const _MetricColumn({required this.label, required this.value, required this.alert});

  final String label;
  final String value;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF6B7280),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: alert ? const Color(0xFFDC2626) : const Color(0xFF111827),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: const [
          Icon(Icons.sensors_rounded, size: 48, color: Color(0xFFCBD5F5)),
          SizedBox(height: 12),
          Text(
            'No sensor data yet',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: Color(0xFF4B5563),
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Once sensors are connected, you\'ll see live readings here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF9CA3AF)),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E5),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFF59E0B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: const TextStyle(
              color: Color(0xFF92400E),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}
