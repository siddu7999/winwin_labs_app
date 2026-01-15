import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:winwin_labs_app/services/auth_token_provider.dart';

class SensorSettingsScreen extends StatefulWidget {
  const SensorSettingsScreen({
    super.key,
    required this.devicePk,
    required this.deviceId,
    required this.deviceName,
    required this.location,
    required this.minThreshold,
    required this.maxThreshold,
    required this.minHumidity,
    required this.maxHumidity,
    required this.unit,
  });

  final String devicePk;
  final String deviceId;
  final String deviceName;
  final String location;
  final double? minThreshold;
  final double? maxThreshold;
  final double? minHumidity;
  final double? maxHumidity;
  final String unit;

  @override
  State<SensorSettingsScreen> createState() => _SensorSettingsScreenState();
}

class _SensorSettingsScreenState extends State<SensorSettingsScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _locationController;
  late final TextEditingController _minTempController;
  late final TextEditingController _maxTempController;
  late final TextEditingController _minHumidityController;
  late final TextEditingController _maxHumidityController;

  bool _alertsEnabled = true;
  bool _snoozeEnabled = false;
  bool _isSaving = false;

  late final String _initialUnit;
  late String _unit;
  late final double? _initialMinTempC;
  late final double? _initialMaxTempC;
  late final double? _initialMinHumidity;
  late final double? _initialMaxHumidity;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.deviceName);
    _locationController = TextEditingController(text: widget.location);
    _minTempController = TextEditingController(text: _formatNumber(widget.minThreshold));
    _maxTempController = TextEditingController(text: _formatNumber(widget.maxThreshold));
    _minHumidityController = TextEditingController(text: _formatNumber(widget.minHumidity));
    _maxHumidityController = TextEditingController(text: _formatNumber(widget.maxHumidity));

    _initialUnit = widget.unit.toUpperCase() == 'F' ? 'F' : 'C';
    _unit = _initialUnit;
    _initialMinTempC = _toCelsiusValue(widget.minThreshold, _initialUnit);
    _initialMaxTempC = _toCelsiusValue(widget.maxThreshold, _initialUnit);
    _initialMinHumidity = widget.minHumidity;
    _initialMaxHumidity = widget.maxHumidity;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _locationController.dispose();
    _minTempController.dispose();
    _maxTempController.dispose();
    _minHumidityController.dispose();
    _maxHumidityController.dispose();
    super.dispose();
  }

  String get _unitLabel => _unit == 'F' ? '°F' : '°C';

  String _formatNumber(double? value) {
    if (value == null) return '';
    final double rounded = double.parse(value.toStringAsFixed(1));
    final bool isWhole = rounded.truncateToDouble() == rounded;
    return isWhole ? rounded.toInt().toString() : rounded.toStringAsFixed(1);
  }

  double? _toCelsiusValue(double? value, String fromUnit) {
    if (value == null) return null;
    return fromUnit == 'F' ? _toCelsius(value) : value;
  }

  double _toCelsius(double value) => (value - 32) * 5 / 9;

  double _toFahrenheit(double value) => (value * 9 / 5) + 32;

  void _changeUnit(String nextUnit) {
    if (_unit == nextUnit) return;
    final bool toCelsius = nextUnit == 'C';
    setState(() {
      _convertTemperatureControllers(toCelsius: toCelsius);
      _unit = nextUnit;
    });
  }

  void _convertTemperatureControllers({required bool toCelsius}) {
    final controllers = [_minTempController, _maxTempController];
    for (final controller in controllers) {
      final String text = controller.text.trim();
      if (text.isEmpty) continue;
      final double? value = double.tryParse(text);
      if (value == null) continue;
      final double converted = toCelsius ? _toCelsius(value) : _toFahrenheit(value);
      controller.text = converted.toStringAsFixed(1);
    }
  }

  double? _parseControllerValue(TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    return double.tryParse(text);
  }

  bool _almostEqual(double? a, double? b, {double tolerance = 0.05}) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return (a - b).abs() < tolerance;
  }

  Future<void> _saveChanges() async {
    if (_isSaving) return;
    if (widget.devicePk.isEmpty) {
      _showSnackBar('Device identifier missing', backgroundColor: Colors.red);
      return;
    }

    final String name = _nameController.text.trim();
    final String location = _locationController.text.trim();
    if (name.isEmpty) {
      _showSnackBar('Please enter a sensor name', backgroundColor: Colors.red);
      return;
    }
    if (location.isEmpty) {
      _showSnackBar('Please enter a location name', backgroundColor: Colors.red);
      return;
    }

    final double? minTemp = _parseControllerValue(_minTempController);
    final double? maxTemp = _parseControllerValue(_maxTempController);
    final double? minHumidity = _parseControllerValue(_minHumidityController);
    final double? maxHumidity = _parseControllerValue(_maxHumidityController);

    if (minTemp == null || maxTemp == null) {
      _showSnackBar('Enter both min and max temperature values', backgroundColor: Colors.red);
      return;
    }
    if (minHumidity == null || maxHumidity == null) {
      _showSnackBar('Enter both min and max humidity values', backgroundColor: Colors.red);
      return;
    }
    if (minTemp >= maxTemp) {
      _showSnackBar('Min temperature must be less than max temperature', backgroundColor: Colors.red);
      return;
    }
    if (minHumidity >= maxHumidity) {
      _showSnackBar('Min humidity must be less than max humidity', backgroundColor: Colors.red);
      return;
    }
    if (minHumidity < 0 || maxHumidity > 100) {
      _showSnackBar('Humidity values must be between 0 and 100', backgroundColor: Colors.red);
      return;
    }

    final updates = <String, dynamic>{};
    if (name != widget.deviceName) {
      updates['device_name'] = name;
    }
    if (location != widget.location) {
      updates['location_name'] = location;
    }

    final double? minTempC = _toCelsiusValue(minTemp, _unit);
    final double? maxTempC = _toCelsiusValue(maxTemp, _unit);
    if (!_almostEqual(minTempC, _initialMinTempC)) {
      updates['min_temp'] = minTemp;
    }
    if (!_almostEqual(maxTempC, _initialMaxTempC)) {
      updates['max_temp'] = maxTemp;
    }
    if (!_almostEqual(minHumidity, _initialMinHumidity)) {
      updates['humid_low'] = minHumidity;
    }
    if (!_almostEqual(maxHumidity, _initialMaxHumidity)) {
      updates['humid_high'] = maxHumidity;
    }
    if (_unit != _initialUnit) {
      updates['unit'] = _unit;
    }

    if (updates.isEmpty) {
      _showSnackBar('No changes to save');
      return;
    }

    final baseUrl = dotenv.env['BASE_URL'];
    if (baseUrl == null || baseUrl.isEmpty) {
      _showSnackBar('BASE_URL not configured', backgroundColor: Colors.red);
      return;
    }

    final token = await AuthTokenProvider.accessToken();
    if (token == null || token.isEmpty) {
      _showSnackBar('Please sign in again', backgroundColor: Colors.red);
      return;
    }

    setState(() => _isSaving = true);

    try {
      final uri = Uri.parse('$baseUrl/api/devices/${widget.devicePk}');
      final response = await http.put(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(updates),
      );

      if (response.statusCode != 200) {
        String message = 'Update failed (${response.statusCode})';
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
            message = decoded['detail'].toString();
          }
        } catch (_) {}
        throw Exception(message);
      }

      if (!mounted) return;
      _showSnackBar('Sensor updated successfully');
      Navigator.of(context).pop(true);
    } catch (error) {
      _showSnackBar(
        error.toString().replaceFirst('Exception: ', ''),
        backgroundColor: Colors.red,
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showSnackBar(String message, {Color backgroundColor = Colors.black87}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: backgroundColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FF),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          color: const Color(0xFF111827),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'Sensor settings',
          style: TextStyle(
            color: Color(0xFF111827),
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _SectionCard(
            title: 'General',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _nameController,
                  decoration: const InputDecoration(labelText: 'Sensor name'),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _locationController,
                  decoration: const InputDecoration(labelText: 'Location'),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Device ID',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  widget.deviceId.isEmpty ? 'Unavailable' : widget.deviceId,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionCard(
            title: 'Thresholds',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Temperature unit',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                    ToggleButtons(
                      borderRadius: BorderRadius.circular(20),
                      constraints: const BoxConstraints(minHeight: 36, minWidth: 56),
                      isSelected: [_unit == 'C', _unit == 'F'],
                      onPressed: (index) => _changeUnit(index == 0 ? 'C' : 'F'),
                      children: const [
                        Text('°C'),
                        Text('°F'),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _minTempController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(labelText: 'Min temperature ($_unitLabel)'),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextField(
                        controller: _maxTempController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(labelText: 'Max temperature ($_unitLabel)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _minHumidityController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Min humidity (%)'),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextField(
                        controller: _maxHumidityController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Max humidity (%)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Humidity must stay between 0% and 100%',
                  style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionCard(
            title: 'Active alerts',
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Set sensor alerts'),
                  value: _alertsEnabled,
                  onChanged: (value) => setState(() => _alertsEnabled = value),
                ),
                SwitchListTile(
                  title: const Text('Enable snooze settings'),
                  value: _snoozeEnabled,
                  onChanged: (value) => setState(() => _snoozeEnabled = value),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          ElevatedButton(
            onPressed: _isSaving ? null : _saveChanges,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2563EB),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            child: _isSaving
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(Colors.white)),
                  )
                : const Text('Save changes'),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Disable sensor coming soon.')),
              );
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFDC2626),
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            child: const Text('Disable sensor'),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}
