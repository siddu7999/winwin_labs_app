import 'dart:convert';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:winwin_labs_app/models/telemetry_point.dart';
import 'package:winwin_labs_app/screens/telemetry_log_screen.dart';
import 'package:winwin_labs_app/screens/sensor_settings_screen.dart';
import 'package:winwin_labs_app/services/api_client.dart';

DateTime? _parseFlexibleDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is int) {
    final int milliseconds =
        value.abs() > 1000000000000 ? value : value * 1000;
    return DateTime.fromMillisecondsSinceEpoch(milliseconds);
  }
  if (value is double) {
    final int milliseconds =
        value.abs() > 1000000000000 ? value.toInt() : (value * 1000).toInt();
    return DateTime.fromMillisecondsSinceEpoch(milliseconds);
  }
  if (value is Map<String, dynamic>) {
    for (final candidate in [
      'timestamp',
      'time',
      'recorded_at',
      'created_at',
      'start',
      'from',
      'begin',
      'bucket_start',
      'bucket',
      'period',
      'start_time',
    ]) {
      final parsed = _parseFlexibleDate(value[candidate]);
      if (parsed != null) return parsed;
    }
    return null;
  }

  final String s = value.toString().trim();
  if (s.isEmpty) return null;

  try {
    return DateTime.parse(s);
  } catch (_) {
    for (final pattern in const [
      'yyyy-MM-dd HH:mm:ss',
      'yyyy/MM/dd HH:mm:ss',
      'MM/dd/yyyy HH:mm:ss',
      'MMM d, yyyy HH:mm:ss',
      'yyyy-MM-dd',
      'MM/dd/yyyy',
    ]) {
      try {
        return DateFormat(pattern).parse(s, true).toLocal();
      } catch (_) {}
    }
  }
  return null;
}

double? _toDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}

double _fahrenheitToC(double f) => (f - 32.0) * (5 / 9);

class EquipmentDetailScreen extends StatefulWidget {
  final String devicePk;
  final String deviceId;
  final String equipmentName;
  final String location;
  final double currentTemp;
  final double? currentHumidity;
  final double targetTemp;
  final String status;
  final String updatedTime;
  final List<FlSpot> chartData;
  final double? minThreshold;
  final double? maxThreshold;
  final double? minHumidity;
  final double? maxHumidity;
  final String unit;

  const EquipmentDetailScreen({
    super.key,
    required this.devicePk,
    required this.deviceId,
    required this.equipmentName,
    required this.location,
    required this.currentTemp,
    this.currentHumidity,
    required this.targetTemp,
    required this.status,
    required this.updatedTime,
    required this.chartData,
    this.minThreshold,
    this.maxThreshold,
    this.minHumidity,
    this.maxHumidity,
    this.unit = 'C',
  });

  @override
  State<EquipmentDetailScreen> createState() => _EquipmentDetailScreenState();
}

class _EquipmentDetailScreenState extends State<EquipmentDetailScreen> {
  bool _loadingTelemetry = false;
  String? _telemetryError;
  List<FlSpot> _temperatureSpots = [];
  List<FlSpot> _humiditySpots = [];
  DateTime? _lastTelemetryTimestamp;
  double? _latestTemperature;
  double? _latestHumidity;
  double? _chartMinY;
  double? _chartMaxY;
  DateTime? _chartStart;
  DateTime? _chartEnd;
  _TelemetryRange _selectedRange = _TelemetryRange.today;
  List<TelemetryPoint> _telemetryPoints = const [];

  @override
  void initState() {
    super.initState();
    _temperatureSpots = widget.chartData;
    _latestTemperature = widget.currentTemp;
    _latestHumidity = widget.currentHumidity;
    _humiditySpots = _seedHumiditySpots(widget.currentHumidity);
    if (widget.deviceId.isEmpty) {
      _telemetryError = 'Device ID unavailable';
    } else {
      _loadTelemetry(range: _selectedRange, silent: false);
    }
  }

  Future<void> _loadTelemetry({required _TelemetryRange range, bool silent = true}) async {
    if (widget.deviceId.isEmpty) {
      if (!mounted) return;
      setState(() {
        _loadingTelemetry = false;
        _telemetryError = 'Device ID unavailable';
      });
      return;
    }

    if (mounted && !silent) {
      setState(() {
        _loadingTelemetry = true;
        _telemetryError = null;
      });
    }

    try {
      final api = ApiClient();
      final Map<String, String> query = {
        'metric': 'temperature',
        ...range.queryParameters,
      };

      final response = await api.get(
        '/api/devices/${widget.deviceId}/telemetry',
        queryParameters: query,
      );

      final String body = response.body.trim();
      if (body.isEmpty) {
        throw Exception('No usable telemetry data returned');
      }

      final dynamic decoded = jsonDecode(body);
      List<dynamic>? rows;

      if (decoded is List) {
        rows = decoded;
      } else if (decoded is Map<String, dynamic>) {
        const keys = ['telemetry', 'data', 'items', 'results', 'readings', 'measurements'];
        for (final key in keys) {
          final value = decoded[key];
          if (value is List) {
            rows = value;
            break;
          }
        }
        if (rows == null) {
          for (final value in decoded.values) {
            if (value is List) {
              rows = value;
              break;
            }
            if (value is Map<String, dynamic>) {
              for (final nested in value.values) {
                if (nested is List) {
                  rows = nested;
                  break;
                }
              }
              if (rows != null) break;
            }
          }
        }
      }

      if (rows == null) {
        throw Exception('No usable telemetry data returned');
      }

      final List<TelemetryPoint> points = [];
      for (final raw in rows) {
        if (raw is Map<String, dynamic>) {
          final point = _telemetryPointFromJson(raw);
          if (point != null) points.add(point);
        }
      }

      if (points.isEmpty) {
        throw Exception('No usable telemetry data returned');
      }

      points.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      _applyTelemetry(points);
    } on ApiException catch (error) {
      final String message = error.message;
      if (!mounted) return;
      setState(() {
        _telemetryError = message.isEmpty ? 'Unable to load telemetry right now' : message;
      });
    } catch (error) {
      final String message = error.toString().replaceFirst('Exception: ', '').trim();
      if (!mounted) return;
      setState(() {
        _telemetryError = message.isEmpty ? 'Unable to load telemetry right now' : message;
      });
    } finally {
      if (mounted && !silent) {
        setState(() => _loadingTelemetry = false);
      }
    }
  }

  void _applyTelemetry(List<TelemetryPoint> points) {
    if (!mounted || points.isEmpty) return;

    final DateTime start = points.first.timestamp;
    final List<FlSpot> spots = [];
    double minY = points.first.temperatureC;
    double maxY = minY;

    for (var index = 0; index < points.length; index++) {
      final TelemetryPoint point = points[index];
      final double minutes = point.timestamp.difference(start).inMinutes.toDouble();
      final double xValue = (minutes <= 0 && spots.isNotEmpty) ? spots.last.x + 1 : minutes;
      final double yValue = point.temperatureC;
      minY = math.min(minY, yValue);
      maxY = math.max(maxY, yValue);
      spots.add(FlSpot(xValue, yValue));
    }

    final double spread = (maxY - minY).abs();
    final double padding = spread < 0.5 ? 1.0 : spread * 0.15;

    setState(() {
      _temperatureSpots = spots;
      _chartMinY = minY - padding;
      _chartMaxY = maxY + padding;
      _chartStart = start;
      _chartEnd = points.last.timestamp;
      _lastTelemetryTimestamp = points.last.timestamp;
      _latestTemperature = points.last.temperatureC;
      _telemetryError = null;
      _telemetryPoints = points;
    });
  }

  void _showComingSoon(String label) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label coming soon.')),
    );
  }

  double _calculateMinFromSpots(List<FlSpot> spots) {
    if (spots.isEmpty) {
      final double base = _latestTemperature ?? widget.currentTemp;
      return base - 2;
    }
    double minY = spots.first.y;
    double maxY = spots.first.y;
    for (final spot in spots) {
      minY = math.min(minY, spot.y);
      maxY = math.max(maxY, spot.y);
    }
    final double spread = (maxY - minY).abs();
    final double padding = spread < 0.5 ? 1.0 : spread * 0.15;
    return minY - padding;
  }

  double _calculateMaxFromSpots(List<FlSpot> spots) {
    if (spots.isEmpty) {
      final double base = _latestTemperature ?? widget.currentTemp;
      return base + 2;
    }
    double minY = spots.first.y;
    double maxY = spots.first.y;
    for (final spot in spots) {
      minY = math.min(minY, spot.y);
      maxY = math.max(maxY, spot.y);
    }
    final double spread = (maxY - minY).abs();
    final double padding = spread < 0.5 ? 1.0 : spread * 0.15;
    return maxY + padding;
  }

  String _formatUpdatedLabel() {
    if (_lastTelemetryTimestamp != null) {
      final DateTime localTs = _lastTelemetryTimestamp!.toLocal();
      final Duration age = DateTime.now().difference(localTs);
      final DateFormat formatter =
          age.inHours < 24 ? DateFormat('h:mm a') : DateFormat('MMM d, h:mm a');
      return formatter.format(localTs);
    }
    final String fallback = widget.updatedTime.trim();
    if (fallback.isEmpty) return '-';
    return fallback;
  }

  Widget _buildRangeSelector() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: _TelemetryRange.values.map((range) {
        final bool selected = _selectedRange == range;
        return ChoiceChip(
          label: Text(
            range.label,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : const Color(0xFF1F2937),
            ),
          ),
          selected: selected,
          showCheckmark: false,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor: const Color(0xFFF1F5F9),
          selectedColor: const Color(0xFF2563EB),
          pressElevation: 0,
          onSelected: (value) {
            if (value) _changeTelemetryRange(range);
          },
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        );
      }).toList(),
    );
  }

  Widget _buildHeaderCard(Color statusColor, String updatedLabel, String deltaLabel) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 30,
            offset: Offset(0, 20),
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
                      widget.equipmentName,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined, size: 16, color: Color(0xFF94A3B8)),
                        const SizedBox(width: 4),
                        Text(
                          widget.location,
                          style: const TextStyle(color: Color(0xFF94A3B8), fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  widget.status,
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _summaryPill(
                icon: Icons.thermostat_rounded,
                label: 'Target ${_formatStoredTemperature(widget.targetTemp)}',
              ),
              _summaryPill(
                icon: Icons.swap_vert_rounded,
                label: 'Δ $deltaLabel',
              ),
              _summaryPill(
                icon: Icons.schedule_rounded,
                label: updatedLabel.isEmpty ? 'Updated –' : 'Updated $updatedLabel',
              ),
            ],
          ),
          const SizedBox(height: 20),
          _buildRangeSelector(),
        ],
      ),
    );
  }

  Widget _buildTemperatureCard({
    required String temperatureLabel,
    required String deltaLabel,
    required String updatedLabel,
    required bool isAlert,
  }) {
    final Color valueColor = isAlert ? const Color(0xFFDC2626) : const Color(0xFF059669);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x11000000),
            blurRadius: 30,
            offset: Offset(0, 16),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Temperature',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => _showComingSoon('Share'),
                icon: const Icon(Icons.share_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            temperatureLabel,
            style: TextStyle(
              color: valueColor,
              fontSize: 40,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Target ${_formatStoredTemperature(widget.targetTemp)} • Δ $deltaLabel',
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Container(
              height: 170,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFEFF4FF), Color(0xFFF8FAFF)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: _buildTelemetryChart(const Color(0xFF2563EB)),
            ),
          ),
          const SizedBox(height: 16),
          _ThresholdRow(rangeLabel: _formatThresholdRange()),
          const SizedBox(height: 12),
          Text(
            'Last updated $updatedLabel',
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildHumidityCard({
    required String humidityLabel,
    required String updatedLabel,
    required bool isAlert,
  }) {
    final Color valueColor = isAlert ? const Color(0xFFDC2626) : const Color(0xFF0EA5E9);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x11000000),
            blurRadius: 30,
            offset: Offset(0, 16),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Humidity',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              CircleAvatar(
                radius: 16,
                backgroundColor: const Color(0xFFE0F2FE),
                child: Icon(Icons.shield_moon_rounded, color: valueColor, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            humidityLabel,
            style: TextStyle(
              color: valueColor,
              fontSize: 34,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Ambient humidity',
            style: TextStyle(
              color: Color(0xFF94A3B8),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Container(
              height: 150,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
              decoration: BoxDecoration(
                color: const Color(0xFFF0F9FF),
                borderRadius: BorderRadius.circular(20),
              ),
              child: _buildHumidityChart(),
            ),
          ),
          const SizedBox(height: 16),
          _ThresholdRow(
            rangeLabel: _formatHumidityRange(),
            title: 'Threshold range',
          ),
          const SizedBox(height: 12),
          Text(
            'Last updated $updatedLabel',
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryLogTile() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: _openTelemetryLog,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                color: Color(0x12000000),
                blurRadius: 24,
                offset: Offset(0, 16),
              ),
            ],
          ),
          child: Row(
            children: const [
              Icon(Icons.bar_chart_rounded, color: Color(0xFF1D4ED8)),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Telemetry Log',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: Color(0xFF9CA3AF)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryPill({required IconData icon, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F6FB),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: const Color(0xFF64748B)),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF475569),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  void _changeTelemetryRange(_TelemetryRange range) {
    if (_selectedRange == range) return;
    setState(() {
      _selectedRange = range;
      _loadingTelemetry = true;
      _telemetryError = null;
    });
    _loadTelemetry(range: range, silent: false);
  }

  String _formatThresholdRange() {
    final double? min = widget.minThreshold;
    final double? max = widget.maxThreshold;
    if (min != null && max != null) {
      return '${_formatStoredTemperature(min)} - ${_formatStoredTemperature(max)}';
    }
    final double lower = widget.targetTemp - 1.0;
    final double upper = widget.targetTemp + 1.0;
    return '${_formatStoredTemperature(lower)} - ${_formatStoredTemperature(upper)}';
  }

  String _formatHumidityRange() {
    final double? min = widget.minHumidity;
    final double? max = widget.maxHumidity;
    if (min != null && max != null) {
      return '${min.toStringAsFixed(0)}% - ${max.toStringAsFixed(0)}%';
    }
    if (min != null) {
      return '${min.toStringAsFixed(0)}% - 100%';
    }
    if (max != null) {
      return '0% - ${max.toStringAsFixed(0)}%';
    }
    return 'Not configured';
  }

  String get _unitSymbol => widget.unit.toUpperCase() == 'F' ? '°F' : '°C';

  double _displayTemperature(double valueC) {
    return widget.unit.toUpperCase() == 'F' ? (valueC * 9 / 5) + 32 : valueC;
  }

  String _formatStoredTemperature(double value) {
    return '${value.toStringAsFixed(1)}$_unitSymbol';
  }

  String _formatReadingTemperature(double valueC) {
    return '${_displayTemperature(valueC).toStringAsFixed(1)}$_unitSymbol';
  }

  bool _isTemperatureOutOfRange(double valueC) {
    final double reading = _displayTemperature(valueC);
    final double? min = widget.minThreshold;
    final double? max = widget.maxThreshold;
    if (min != null && reading < min) return true;
    if (max != null && reading > max) return true;
    return false;
  }

  bool _isHumidityOutOfRange(double? humidity) {
    if (humidity == null) return false;
    final double? min = widget.minHumidity;
    final double? max = widget.maxHumidity;
    if (min != null && humidity < min) return true;
    if (max != null && humidity > max) return true;
    return false;
  }

  double _computeLeftInterval(double minY, double maxY) {
    final double spread = (maxY - minY).abs();
    if (spread <= 0) return 1;
    if (spread <= 2) return 0.5;
    if (spread <= 5) return 1;
    if (spread <= 10) return 2;
    return (spread / 4).ceilToDouble();
  }

  Widget _buildLeftTitle(double value, TitleMeta meta) {
    return SideTitleWidget(
      axisSide: meta.axisSide,
      space: 6,
      child: Text(
        '${value.toStringAsFixed(value.abs() < 1 ? 1 : 0)}°',
        style: const TextStyle(
          color: Color(0xFF94A3B8),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildBottomTitle(double value, TitleMeta meta) {
    if (_chartStart == null) {
      return const SizedBox.shrink();
    }
    final int clampedMinutes = value.isNaN
        ? 0
        : value.clamp(0, double.maxFinite).round();
    DateTime labelTime = _chartStart!.add(Duration(minutes: clampedMinutes));
    if (_chartEnd != null && labelTime.isAfter(_chartEnd!)) {
      labelTime = _chartEnd!;
    }
    final DateFormat format = _selectedRange == _TelemetryRange.today
        ? DateFormat('ha')
        : DateFormat('MMM d');
    return SideTitleWidget(
      axisSide: meta.axisSide,
      space: 6,
      child: Text(
        format.format(labelTime),
        style: const TextStyle(
          color: Color(0xFF94A3B8),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildTelemetryChart(Color chartColor) {
    final List<FlSpot> spots =
        _temperatureSpots.isNotEmpty ? _temperatureSpots : widget.chartData;

    if (_loadingTelemetry && spots.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_telemetryError != null && spots.isEmpty) {
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.show_chart, color: Color(0xFFB91C1C)),
              const SizedBox(height: 12),
              Text(
                _telemetryError!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFB91C1C),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () => _loadTelemetry(range: _selectedRange, silent: false),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
            ],
          );
    }

    if (spots.isEmpty) {
      return const Center(
        child: Text(
          'No telemetry data yet',
          style: TextStyle(color: Color(0xFF6B7280), fontWeight: FontWeight.w600),
        ),
      );
    }

    final int lastIndex = spots.length - 1;
    final FlSpot lastSpot = spots[lastIndex];
    final double minY = _chartMinY ?? _calculateMinFromSpots(spots);
    final double maxY = _chartMaxY ?? _calculateMaxFromSpots(spots);
    final double maxX = lastSpot.x == 0 ? spots.length.toDouble() : lastSpot.x;
    final bool hasError = _telemetryError != null;
    final bool hasWindow =
        _chartStart != null && _chartEnd != null && _chartEnd!.isAfter(_chartStart!);
    final double bottomInterval = hasWindow
        ? _selectedRange.bottomInterval(maxX)
        : (maxX <= 0 ? 1 : maxX);
    final double leftInterval = _computeLeftInterval(minY, maxY);

    final LineChart chart = LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: minY,
        maxY: maxY,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (value) => FlLine(
            color: const Color(0xFFE2E8F0),
            strokeWidth: 1,
            dashArray: const [6, 6],
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              interval: leftInterval,
              getTitlesWidget: _buildLeftTitle,
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: hasWindow,
              reservedSize: 32,
              interval: bottomInterval,
              getTitlesWidget: _buildBottomTitle,
            ),
          ),
        ),
        borderData: FlBorderData(show: false),
        lineTouchData: LineTouchData(enabled: false),
        extraLinesData: ExtraLinesData(verticalLines: [
          VerticalLine(
            x: lastSpot.x,
            dashArray: const [4, 4],
            color: chartColor.withValues(alpha: 0.35),
            strokeWidth: 1.5,
          ),
        ]),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.45,
            barWidth: 3,
            color: chartColor,
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  chartColor.withValues(alpha: 0.20),
                  chartColor.withValues(alpha: 0.05),
                ],
              ),
            ),
            dotData: FlDotData(
              show: true,
              checkToShowDot: (spot, barData) =>
                  barData.spots.indexOf(spot) == lastIndex,
              getDotPainter: (spot, percent, barData, index) =>
                  FlDotCirclePainter(
                radius: 5,
                color: Colors.white,
                strokeWidth: 3,
                strokeColor: chartColor,
              ),
            ),
          ),
        ],
      ),
    );

    if (!hasError) return chart;

    return Stack(
      children: [
        Positioned.fill(child: chart),
        Positioned(
          top: 8,
          right: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(999),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x14000000),
                  blurRadius: 8,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Text(
              'Showing cached data',
              style: TextStyle(
                color: chartColor,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHumidityChart() {
    if (_humiditySpots.isEmpty) {
      return const Center(
        child: Text(
          'No humidity data yet',
          style: TextStyle(color: Color(0xFF6B7280), fontWeight: FontWeight.w600),
        ),
      );
    }

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: _humiditySpots.length - 1,
        minY: 0,
        maxY: 100,
        titlesData: FlTitlesData(
          show: false,
        ),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 10,
          getDrawingHorizontalLine: (value) => FlLine(
            color: const Color(0xFFE0E7FF),
            strokeWidth: 1,
            dashArray: const [4, 6],
          ),
        ),
        borderData: FlBorderData(show: false),
        lineBarsData: [
          LineChartBarData(
            spots: _humiditySpots,
            isCurved: true,
            color: const Color(0xFF0EA5E9),
            barWidth: 3,
            dotData: FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF0EA5E9).withOpacity(0.18),
                  Colors.transparent,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _statusChipColor(String status) {
    final normalized = status.toLowerCase();
    if (normalized.contains('critical') || normalized.contains('out')) {
      return const Color(0xFFB91C1C);
    }
    if (normalized.contains('near') || normalized.contains('warn')) {
      return const Color(0xFFF59E0B);
    }
    return const Color(0xFF059669);
  }


@override
Widget build(BuildContext context) {
  final statusColor = _statusChipColor(widget.status);
  final double temperatureC = _latestTemperature ?? widget.currentTemp;
  final bool isTempAlert = _isTemperatureOutOfRange(temperatureC);
  final double readingDisplay = _displayTemperature(temperatureC);
  final double deltaDisplay = readingDisplay - widget.targetTemp;
  final String deltaLabel = deltaDisplay >= 0
      ? '+${deltaDisplay.toStringAsFixed(1)}$_unitSymbol'
      : '${deltaDisplay.toStringAsFixed(1)}$_unitSymbol';
  final String updatedLabel = _formatUpdatedLabel();
  final double? humidityValue = _latestHumidity ?? widget.currentHumidity;
  final bool showHumidityCard =
      humidityValue != null || widget.minHumidity != null || widget.maxHumidity != null;
  final bool isHumidityAlert = _isHumidityOutOfRange(humidityValue);

  return Scaffold(
    backgroundColor: const Color(0xFFEFF1F5),
    appBar: AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      titleSpacing: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded),
        color: const Color(0xFF111827),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      title: const Text(
        'My sensors',
        style: TextStyle(
          color: Color(0xFF111827),
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Row(
            children: [
              _AppBarIcon(
                icon: Icons.notifications_none_rounded,
                onTap: () => _showComingSoon('Notifications'),
              ),
              const SizedBox(width: 12),
              _AppBarIcon(
                icon: Icons.settings_rounded,
                onTap: _openSensorSettings,
              ),
            ],
          ),
        ),
      ],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeaderCard(statusColor, updatedLabel, deltaLabel),
          const SizedBox(height: 16),
            _buildTemperatureCard(
              temperatureLabel: _formatReadingTemperature(temperatureC),
            deltaLabel: deltaLabel,
            updatedLabel: updatedLabel,
            isAlert: isTempAlert,
          ),
          if (showHumidityCard) ...[
            const SizedBox(height: 16),
            _buildHumidityCard(
              humidityLabel:
                  humidityValue == null ? '--' : '${humidityValue.toStringAsFixed(1)}%',
              updatedLabel: updatedLabel,
              isAlert: isHumidityAlert,
            ),
          ],
          const SizedBox(height: 16),
          _buildTelemetryLogTile(),
          const SizedBox(height: 32),
        ],
      ),
    ),
  );
}

  void _openTelemetryLog() {
    final List<TelemetryPoint> entries =
        _telemetryPoints.isNotEmpty ? _telemetryPoints : _pointsFromChart();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TelemetryLogScreen(
          deviceName: widget.equipmentName,
          entries: entries,
        ),
      ),
    );
  }

  List<TelemetryPoint> _pointsFromChart() {
    if (_temperatureSpots.isEmpty) return const [];
    final DateTime start = DateTime.now().subtract(const Duration(hours: 6));
    return _temperatureSpots.asMap().entries.map((entry) {
      final int index = entry.key;
      final FlSpot spot = entry.value;
      final DateTime timestamp = start.add(Duration(minutes: index * 30));
      return TelemetryPoint(
        timestamp: timestamp,
        temperatureC: spot.y,
        status: TelemetryStatus.ok,
      );
    }).toList();
  }

  void _openSensorSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SensorSettingsScreen(
          devicePk: widget.devicePk,
          deviceId: widget.deviceId,
          deviceName: widget.equipmentName,
          location: widget.location,
          minThreshold: widget.minThreshold,
          maxThreshold: widget.maxThreshold,
          minHumidity: widget.minHumidity,
          maxHumidity: widget.maxHumidity,
          unit: widget.unit,
        ),
      ),
    );
  }
}


TelemetryPoint? _telemetryPointFromJson(Map<String, dynamic> json) {
  DateTime? timestamp = _parseFlexibleDate(
    json['timestamp'] ??
        json['time'] ??
        json['recorded_at'] ??
        json['created_at'] ??
        json['ts'],
  );

  if (timestamp == null) {
    final dynamic nested = json['meta'] ?? json['reading'];
    if (nested is Map<String, dynamic>) {
      timestamp = _parseFlexibleDate(
        nested['timestamp'] ??
            nested['time'] ??
            nested['recorded_at'] ??
            nested['created_at'],
      );
    }
  }

  if (timestamp == null) return null;

  double? temperature = _parseTemperature(json);
  if (temperature == null) {
    final dynamic nested = json['temperature'];
    if (nested is Map<String, dynamic>) {
      temperature = _parseTemperature(nested);
    }
  }

  if (temperature == null) return null;

  TelemetryStatus status = TelemetryStatus.ok;
  final dynamic rawStatus = json['status'] ?? json['state'] ?? json['alert'];
  if (rawStatus != null) {
    final String normalized = rawStatus.toString().toLowerCase();
    if (normalized.contains('alert') || normalized.contains('out')) {
      status = TelemetryStatus.alert;
    }
  }

  return TelemetryPoint(
    timestamp: timestamp,
    temperatureC: temperature,
    status: status,
    );
  }

  List<FlSpot> _seedHumiditySpots(double? currentHumidity) {
    final double base = (currentHumidity ?? 35).clamp(5, 95);
    return List.generate(6, (index) {
      final double wave = math.sin(index / 1.4) * 3.5;
      return FlSpot(index.toDouble(), (base + wave).clamp(0, 100));
    });
  }

double? _parseTemperature(Map<String, dynamic> json) {
  final dynamic rawC = json['temperature_c'] ??
      json['temperatureC'] ??
      json['temp_c'] ??
      json['c'] ??
      json['value'];
  final dynamic rawF = json['temperature_f'] ??
      json['temperatureF'] ??
      json['temp_f'] ??
      json['f'];

  final String? unitRaw =
      json['unit']?.toString() ?? json['temperature_unit']?.toString();

  if (unitRaw != null) {
    final String unit = unitRaw.toLowerCase();
    if (unit.startsWith('f')) {
      final double? f = _toDouble(rawC ?? rawF);
      return f == null ? null : _fahrenheitToC(f);
    }
    if (unit.startsWith('c')) {
      final double? c = _toDouble(rawC ?? rawF);
      if (c != null) return c;
    }
  }

  if (rawC is Map<String, dynamic>) {
    final String? nestedUnit = rawC['unit']?.toString();
    if (nestedUnit != null) {
      final String normalized = nestedUnit.toLowerCase();
      if (normalized.startsWith('f')) {
        final double? nestedF = _toDouble(rawC['value'] ?? rawC['f']);
        if (nestedF != null) return _fahrenheitToC(nestedF);
      } else if (normalized.startsWith('c')) {
        final double? nestedC =
            _toDouble(rawC['value'] ?? rawC['c'] ?? rawC['temperature']);
        if (nestedC != null) return nestedC;
      }
    }

    final double? nestedC =
        _toDouble(rawC['c'] ?? rawC['value'] ?? rawC['temperature']);
    if (nestedC != null) return nestedC;
    final double? nestedF = _toDouble(rawC['f']);
    if (nestedF != null) return _fahrenheitToC(nestedF);
  }

  final double? celsius = _toDouble(rawC);
  if (celsius != null) return celsius;

  if (rawF is Map<String, dynamic>) {
    final double? nestedF =
        _toDouble(rawF['f'] ?? rawF['value'] ?? rawF['temperature']);
    if (nestedF != null) return _fahrenheitToC(nestedF);
  }

  final double? fahrenheit = _toDouble(rawF);
  if (fahrenheit != null) return _fahrenheitToC(fahrenheit);

  final dynamic measurement = json['measurement'];
  if (measurement is Map<String, dynamic>) {
    final double? nested =
        _toDouble(measurement['c'] ?? measurement['value']);
    if (nested != null) return nested;
    final double? nestedF = _toDouble(measurement['f']);
    if (nestedF != null) return _fahrenheitToC(nestedF);
  }

  return null;
}

enum _TelemetryRange { today, week, month }

extension _TelemetryRangeX on _TelemetryRange {
  String get label {
    switch (this) {
      case _TelemetryRange.today:
        return 'Today';
      case _TelemetryRange.week:
        return 'This week';
      case _TelemetryRange.month:
        return 'This month';
    }
  }

  Map<String, String> get queryParameters {
    switch (this) {
      case _TelemetryRange.today:
        return {'period': 'day', 'limit': '96'}; // 15 min samples
      case _TelemetryRange.week:
        return {'period': 'week', 'limit': '168'}; // hourly samples
      case _TelemetryRange.month:
        return {'period': 'month', 'limit': '240'}; // multi-day samples
    }
  }

  double bottomInterval(double maxX) {
    if (maxX <= 0) return 1;
    switch (this) {
      case _TelemetryRange.today:
        return math.max(maxX / 6, 60); // roughly 1 hour
      case _TelemetryRange.week:
        return math.max(maxX / 7, 1440); // daily
      case _TelemetryRange.month:
        return math.max(maxX / 8, 4320); // every 3 days
    }
  }
}

class _ThresholdRow extends StatelessWidget {
  const _ThresholdRow({required this.rangeLabel, this.title = 'Threshold range'});

  final String rangeLabel;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFFEFF4FF),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(Icons.track_changes_rounded, color: Color(0xFF2563EB)),
        ),
        const SizedBox(width: 12),
        Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF111827),
          ),
        ),
        const Spacer(),
        Text(
          rangeLabel,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: Color(0xFF2563EB),
          ),
        ),
        const SizedBox(width: 6),
        const Icon(Icons.mode_edit_outline_rounded, size: 18, color: Color(0xFF9CA3AF)),
      ],
    );
  }
}

class _AppBarIcon extends StatelessWidget {
  const _AppBarIcon({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shadowColor: const Color(0x16000000),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: const Color(0xFF1F2937)),
        ),
      ),
    );
  }
}
