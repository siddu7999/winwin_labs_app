import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:winwin_labs_app/services/auth_token_provider.dart';

class AddEquipmentScreen extends StatefulWidget {
  const AddEquipmentScreen({super.key});

  @override
  State<AddEquipmentScreen> createState() => _AddEquipmentScreenState();
}

class _AddEquipmentScreenState extends State<AddEquipmentScreen> {
  final TextEditingController _deviceNameController = TextEditingController();
  final TextEditingController _locationNameController = TextEditingController();
  final TextEditingController _deviceIdController = TextEditingController();
  final TextEditingController _minTempController = TextEditingController();
  final TextEditingController _maxTempController = TextEditingController();
  final TextEditingController _minHumidityController = TextEditingController();
  final TextEditingController _maxHumidityController = TextEditingController();

  bool _isConnected = false;
  bool _enableAlerts = false;
  String _alertDelay = '1 min';
  bool _isCelsius = true;

  double _toFahrenheit(double celsius) => (celsius * 9 / 5) + 32;
  double _toCelsius(double fahrenheit) => (fahrenheit - 32) * 5 / 9;

  void _convertTemperatures(bool toCelsius) {
    setState(() {
      List<TextEditingController> controllers = [
        _minTempController,
        _maxTempController,
      ];
      for (var controller in controllers) {
        if (controller.text.trim().isEmpty) continue;
        try {
          double value = double.parse(controller.text.trim());
          controller.text = toCelsius
              ? _toCelsius(value).toStringAsFixed(1)
              : _toFahrenheit(value).toStringAsFixed(1);
        } catch (_) {}
      }
    });
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  Future<void> _testDeviceConnection() async {
    final deviceId = _deviceIdController.text.trim();
    if (deviceId.isEmpty) {
      _showError("Device ID required for connection test");
      return;
    }

    try {
      final baseUrl = dotenv.env['BASE_URL']!;
      final url = Uri.parse('$baseUrl/api/devices/test-connection');
      final res = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"device_id": deviceId}),
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        setState(() {
          _isConnected = data["connected"] == true;
        });
      } else {
        _showError("Failed to test connection");
      }
    } catch (e) {
      _showError("Connection test error: $e");
    }
  }

  Future<void> _validateAndSubmit() async {
    final requiredFields = {
      'Device Name': _deviceNameController.text,
      'Location Name': _locationNameController.text,
      'Device ID': _deviceIdController.text,
      'Min Temp': _minTempController.text,
      'Max Temp': _maxTempController.text,
      'Min Humidity (%)': _minHumidityController.text,
      'Max Humidity (%)': _maxHumidityController.text,
    };

    for (var entry in requiredFields.entries) {
      if (entry.value.trim().isEmpty) {
        _showError("Please fill in ${entry.key}");
        return;
      }
      if (((entry.key.contains("Temp")) || entry.key.contains("Humidity")) &&
          double.tryParse(entry.value) == null) {
        _showError("${entry.key} must be a valid number");
        return;
      }
    }

    double minTemp = double.parse(_minTempController.text.trim());
    double maxTemp = double.parse(_maxTempController.text.trim());
    double minHumid = double.parse(_minHumidityController.text.trim());
    double maxHumid = double.parse(_maxHumidityController.text.trim());

    if (minTemp >= maxTemp) {
      _showError("Min Temp should be less than Max Temp");
      return;
    }
    if (minHumid >= maxHumid) {
      _showError("Min Humidity should be less than Max Humidity");
      return;
    }
    if (minHumid < 0 || maxHumid > 100) {
      _showError("Humidity must be between 0 and 100");
      return;
    }

    final payload = {
      "device_name": _deviceNameController.text.trim(),
      "location_name": _locationNameController.text.trim(),
      "device_id": _deviceIdController.text.trim(),
      "unit": _isCelsius ? "C" : "F",
      "min_temp": minTemp,
      "max_temp": maxTemp,
      "humid_low": minHumid,
      "humid_high": maxHumid,
      "alert_enabled": _enableAlerts,
      "alert_delay": _alertDelay, // ✅ FIXED: Send as string, not int
    };

    try {
      final baseUrl = dotenv.env['BASE_URL']!;
      final url = Uri.parse('$baseUrl/api/devices');
      final accessToken = await AuthTokenProvider.accessToken();
      if (accessToken == null || accessToken.isEmpty) {
        _showError("You are not logged in. Please sign in again.");
        return;
      }

      final res = await http.post(
        url,
        headers: {
          "Content-Type": "application/json",
          "Authorization": "Bearer $accessToken",
        },
        body: jsonEncode(payload),
      );

      if (res.statusCode == 200) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Device added successfully!")),
        );
        // Navigate to Home and refresh list
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      } else {
        final err = jsonDecode(res.body);
        _showError("Error: ${err["detail"] ?? "Failed to add device"}");
      }
    } catch (e) {
      _showError("Connection error: $e");
    }
  }

  Widget _buildTextField(TextEditingController controller, String label) {
    bool isTempOrNumberField =
        label.contains('Temp') || label.contains('Humidity') || label.contains('Critical') || label.contains('ID');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            color: Color(0xFF2E3138),
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          keyboardType: isTempOrNumberField
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: InputDecoration(
            hintText: 'Enter $label',
            filled: true,
            fillColor: const Color(0xFFF7F8FB),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            enabledBorder: OutlineInputBorder(
              borderSide: const BorderSide(color: Color(0xFFE6E9F2)),
              borderRadius: BorderRadius.circular(14),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: const BorderSide(color: Color(0xFF6366F1)),
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _withSpacing(List<Widget> children, {double spacing = 16}) {
    final spacedChildren = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      spacedChildren.add(children[i]);
      if (i < children.length - 1) {
        spacedChildren.add(SizedBox(height: spacing));
      }
    }
    return spacedChildren;
  }

  Widget _buildSectionCard({
    required String title,
    String? subtitle,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A101828),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1F2937),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(
                color: Color(0xFF6B7280),
              ),
            ),
          ],
          const SizedBox(height: 20),
          ..._withSpacing(children),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final Color statusColor = _isConnected ? const Color(0xFF059669) : const Color(0xFFDC2626);

    return Scaffold(
      backgroundColor: const Color(0xFFF2F4F8),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Color(0xFF1F2937)),
                  ),
                  const Spacer(),
                  const Text(
                    'Home no alerts',
                    style: TextStyle(color: Color(0xFF9CA3AF)),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () {},
                    icon: const Icon(Icons.notifications_none_rounded, color: Color(0xFF1F2937)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x14101828),
                      blurRadius: 28,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      height: 54,
                      width: 54,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFFF4F6FB),
                      ),
                      child: const Icon(
                        Icons.device_thermostat_rounded,
                        size: 30,
                        color: Color(0xFF6366F1),
                      ),
                    ),
                    const SizedBox(width: 16),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'My Store',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111827),
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Sensor Management',
                            style: TextStyle(
                              color: Color(0xFF6B7280),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _buildSectionCard(
                title: 'Device information',
                subtitle: 'Give your sensor a friendly name and location.',
                children: [
                  _buildTextField(_deviceNameController, 'Device Name'),
                  _buildTextField(_locationNameController, 'Location Name'),
                  _buildTextField(_deviceIdController, 'Device ID'),
                ],
              ),
              _buildSectionCard(
                title: 'Connectivity',
                subtitle: 'Make sure the device can check in before adding it.',
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: _isConnected
                          ? const Color(0xFFE6F4EA)
                          : const Color(0xFFFEE2E2),
                    ),
                    child: Row(
                      children: [
                        Container(
                          height: 12,
                          width: 12,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _isConnected ? 'Connected' : 'Not connected',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                        ),
                        Text(
                          _isConnected ? 'Last check just now' : 'Run test to update',
                          style: textTheme.labelSmall?.copyWith(color: const Color(0xFF6B7280)),
                        ),
                      ],
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: ElevatedButton.icon(
                      onPressed: _testDeviceConnection,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF111827),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.wifi_tethering_rounded),
                      label: const Text('Test connection'),
                    ),
                  ),
                ],
              ),
              _buildSectionCard(
                title: 'Normal operating range',
                subtitle: 'Set the temperatures your store is comfortable with.',
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Preferred unit',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF374151),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          children: [
                            const Text('°C'),
                            Switch(
                              value: !_isCelsius,
                              onChanged: (val) {
                                bool newIsCelsius = !val;
                                if (newIsCelsius != _isCelsius) {
                                  _convertTemperatures(newIsCelsius);
                                }
                                setState(() => _isCelsius = newIsCelsius);
                              },
                              activeColor: const Color(0xFF6366F1),
                            ),
                            const Text('°F'),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _buildTextField(
                          _minTempController,
                          'Min Temp (${_isCelsius ? "°C" : "°F"})',
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _buildTextField(
                          _maxTempController,
                          'Max Temp (${_isCelsius ? "°C" : "°F"})',
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(child: _buildTextField(_minHumidityController, 'Min Humidity (%)')),
                      const SizedBox(width: 16),
                      Expanded(child: _buildTextField(_maxHumidityController, 'Max Humidity (%)')),
                    ],
                  ),
                ],
              ),
              _buildSectionCard(
                title: 'Alerts & notifications',
                subtitle: 'Keep an eye on thresholds and decide when to hear from us.',
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Checkbox(
                        value: _enableAlerts,
                        onChanged: (val) => setState(() => _enableAlerts = val ?? false),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Enable temperature alerts',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF374151),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Alert delay',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF374151),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF7F8FB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE6E9F2)),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _alertDelay,
                            onChanged: (val) => setState(() => _alertDelay = val!),
                            items: const [
                              DropdownMenuItem(value: '1 min', child: Text('1 minute')),
                              DropdownMenuItem(value: '5 min', child: Text('5 minutes')),
                              DropdownMenuItem(value: '10 min', child: Text('10 minutes')),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _validateAndSubmit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF111827),
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    elevation: 6,
                  ),
                  child: const Text(
                    'Add device',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
