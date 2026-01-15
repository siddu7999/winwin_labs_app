import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:winwin_labs_app/screens/alerts_history_screen.dart';
import 'package:winwin_labs_app/screens/equipment_detail_screen.dart';
import 'package:winwin_labs_app/screens/sensors_screen.dart';
import 'package:winwin_labs_app/services/alerts_service.dart';
import 'package:winwin_labs_app/services/api_client.dart';
import 'package:winwin_labs_app/services/auth_token_provider.dart';
import 'package:winwin_labs_app/widgets/app_bottom_nav.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'package:supabase_flutter/supabase_flutter.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Prepare for API integration: get BASE_URL from .env
  final baseUrl = dotenv.env['BASE_URL']!;
  List<Map<String, dynamic>> equipmentData = [];
  String? _deviceError;

  static const List<_SnoozeOption> _snoozeOptions = [
    _SnoozeOption(label: 'Disabled', duration: null),
    _SnoozeOption(label: '5 min', duration: Duration(minutes: 5)),
    _SnoozeOption(label: '10 min', duration: Duration(minutes: 10)),
    _SnoozeOption(label: '15 min', duration: Duration(minutes: 15)),
    _SnoozeOption(label: '30 min', duration: Duration(minutes: 30)),
    _SnoozeOption(label: '1 hour', duration: Duration(hours: 1)),
    _SnoozeOption(label: '4 hours', duration: Duration(hours: 4)),
  ];

  List<ActiveAlert> _activeAlerts = const <ActiveAlert>[];
  SnoozeStatus? _snoozeStatus;
  bool _alertsLoading = false;
  String? _alertsError;
  bool _isApplyingSnooze = false;
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();
    // fetchMockEquipment().then((data) {
    //   setState(() {
    //     equipmentData = data;
    //   });
    // });
    fetchDevices();
    _refreshAlerts();
  }

  Future<void> fetchDevices() async {
    try {
      final api = ApiClient();
      final response = await api.get('/api/devices/latest');
      final List data = jsonDecode(response.body) as List;

      List<Map<String, dynamic>> mapped = data.map<Map<String, dynamic>>((raw) {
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
          try { diff = now.difference(DateTime.parse(ts).toUtc()); } catch (_) {}
        }
        final updated = diff == null
            ? '-'
            : diff.inMinutes < 1
                ? 'just now'
                : '${diff.inMinutes} min ago';

        final double targetMid = (minTemp != null && maxTemp != null)
            ? (minTemp + maxTemp) / 2.0
            : (temp ?? 0);

        String status = 'Normal';
        if (temp != null && minTemp != null && maxTemp != null) {
          const double near = 0.5; // °C threshold for "near"
          if (temp < minTemp || temp > maxTemp) {
            status = 'Out of range';
          } else if ((temp - minTemp).abs() <= near || (maxTemp - temp).abs() <= near) {
            status = 'Near threshold';
          } else {
            status = 'Normal';
          }
        }

        return {
          'devicePk': devicePk,
          'deviceId': deviceId,
          'name': deviceName,
          'location': locationName,
          'currentTemp': temp ?? 0.0,
          'humidity': humidity,
          'minTemp': minTemp,
          'maxTemp': maxTemp,
          'minHumidity': minHumidity,
          'maxHumidity': maxHumidity,
          'unit': unit,
          'targetMid': targetMid,
          'status': status,
          'updated': updated,
        };
      }).toList();

      setState(() {
        equipmentData = mapped;
        _deviceError = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        equipmentData = [];
        _deviceError = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        equipmentData = [];
        _deviceError = 'Unable to load devices right now';
      });
    }
  }

  Future<void> _refreshAlerts() async {
    if (!mounted) return;

    setState(() {
      _alertsLoading = true;
      _alertsError = null;
    });

    final token = await AuthTokenProvider.accessToken();
    if (!mounted) return;

    if (token == null || token.isEmpty) {
      setState(() {
        _activeAlerts = const <ActiveAlert>[];
        _snoozeStatus = null;
        _alertsLoading = false;
      });
      return;
    }

    final api = AlertsApi(baseUrl: baseUrl, token: token);

    try {
      final active = await api.fetchActiveAlerts();
      final snooze = await api.fetchSnooze(scope: SnoozeScope.user);

      if (!mounted) return;

      setState(() {
        _activeAlerts = active;
        _snoozeStatus = snooze;
        _alertsLoading = false;
      });
    } on AlertsApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _activeAlerts = const <ActiveAlert>[];
        _alertsError = error.message;
        _alertsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _activeAlerts = const <ActiveAlert>[];
        _alertsError = 'Unable to load alerts right now';
        _alertsLoading = false;
      });
    }
  }

  Future<void> _refreshSnoozeStatus() async {
    final token = await AuthTokenProvider.accessToken();
    if (!mounted) return;

    if (token == null || token.isEmpty) {
      setState(() => _snoozeStatus = null);
      return;
    }

    final api = AlertsApi(baseUrl: baseUrl, token: token);
    try {
      final snooze = await api.fetchSnooze(scope: SnoozeScope.user);
      if (!mounted) return;
      setState(() => _snoozeStatus = snooze);
    } catch (_) {
      // Ignore fetch issues to avoid spamming the user; leaving stale state is OK.
    }
  }

  Future<void> _showSnoozeSheet() async {
    if (!mounted || _isApplyingSnooze) return;

    final ttlSeconds = _snoozeStatus?.ttlSeconds ?? 0;
    _SnoozeOption current = _snoozeOptions.first;

    if (ttlSeconds > 0) {
      final roundedMinutes = (ttlSeconds / 60).round();
      for (final option in _snoozeOptions) {
        if (option.duration != null && option.duration!.inMinutes == roundedMinutes) {
          current = option;
          break;
        }
      }
    }

    final selected = await showModalBottomSheet<_SnoozeOption>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        _SnoozeOption tempSelection = current;
        return StatefulBuilder(
          builder: (context, modalSetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 24,
                bottom: 24 + MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Snooze Notifications',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    "Use snooze settings to prevent repeated notifications for alerts you've already checked.",
                    style: TextStyle(color: Color(0xFF6B7280), fontSize: 14),
                  ),
                  const SizedBox(height: 20),
                  ..._snoozeOptions.map((option) {
                    return RadioListTile<_SnoozeOption>(
                      contentPadding: EdgeInsets.zero,
                      value: option,
                      groupValue: tempSelection,
                      onChanged: (value) {
                        if (value == null) return;
                        modalSetState(() => tempSelection = value);
                      },
                      title: Text(
                        option.label,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    );
                  }),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _isApplyingSnooze
                              ? null
                              : () => Navigator.of(context).pop(tempSelection),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF2563EB),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: const Text('Confirm'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (selected == null) return;
    await _applySnoozeOption(selected);
  }

  Future<void> _applySnoozeOption(_SnoozeOption option) async {
    if (!mounted) return;
    final token = await AuthTokenProvider.accessToken();

    if (!mounted) return;

    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to manage alert snoozing.')),
      );
      return;
    }

    setState(() => _isApplyingSnooze = true);

    final api = AlertsApi(baseUrl: baseUrl, token: token);

    try {
      SnoozeStatus status;
      if (option.duration == null) {
        status = await api.clearSnooze(scope: SnoozeScope.user);
      } else {
        status = await api.setSnooze(scope: SnoozeScope.user, duration: option.duration!);
      }

      if (!mounted) return;

      setState(() => _snoozeStatus = status);

      final message = option.duration == null
          ? 'Alerts resumed'
          : 'Alerts snoozed for ${_formatDuration(option.duration!)}';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );

      if (status.ttlSeconds == null || status.ttlSeconds == 0) {
        await _refreshSnoozeStatus();
      }
    } on AlertsApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to update snooze right now.')),
      );
    } finally {
      if (mounted) {
        setState(() => _isApplyingSnooze = false);
      }
    }
  }

  String? _formatRelativeTime(DateTime? timestamp) {
    if (timestamp == null) return null;

    final now = DateTime.now().toUtc();
    final diff = now.difference(timestamp);

    if (diff.inSeconds < 60) {
      return 'Just now';
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      return '${diff.inHours}h ago';
    }
    return '${diff.inDays}d ago';
  }

  String _formatDuration(Duration duration) {
    if (duration.inMinutes < 60) {
      return '${duration.inMinutes} min';
    }
    if (duration.inMinutes % 60 == 0) {
      final hours = duration.inMinutes ~/ 60;
      return '$hours hr${hours > 1 ? 's' : ''}';
    }
    final hours = duration.inMinutes ~/ 60;
    final minutes = duration.inMinutes % 60;
    return '$hours hr $minutes min';
  }

  String? _formatSnoozeBadge(Duration? duration) {
    if (duration == null) return null;
    if (duration.inHours >= 1) {
      if (duration.inMinutes % 60 == 0) {
        return '${duration.inHours}h';
      }
      final hours = duration.inHours;
      final minutes = duration.inMinutes % 60;
      return '${hours}h ${minutes}m';
    }
    if (duration.inMinutes >= 1) {
      return '${duration.inMinutes}m';
    }
    return '${duration.inSeconds}s';
  }

  Widget _buildActiveAlertsPanel() {
    final snoozeDuration = _snoozeStatus?.remaining;
    final snoozeBadge = _formatSnoozeBadge(snoozeDuration);
    return ActiveAlertsPanel(
      alerts: _activeAlerts,
      isLoading: _alertsLoading,
      errorMessage: _alertsError,
      onRetry: () => _refreshAlerts(),
      onSnooze: () => _showSnoozeSheet(),
      onReviewAll: () => _openAlertHistory(),
      snoozeBadge: snoozeBadge,
      isSnoozeLoading: _isApplyingSnooze,
      relativeTimeBuilder: _formatRelativeTime,
    );
  }

  Future<void> _openAlertHistory() async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => AlertsHistoryScreen(baseUrl: baseUrl),
      ),
    );
    await _refreshAlerts();
  }

  Future<void> _handleLogout() async {
    if (_loggingOut || !mounted) return;
    setState(() => _loggingOut = true);

    try {
      SupabaseClient? supabase;
      try {
        supabase = Supabase.instance.client;
      } catch (_) {
        supabase = null;
      }

      if (supabase == null) {
        throw const AuthException('Supabase is not configured.');
      }

      await supabase.auth.signOut();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('You have been logged out.')));
        Navigator.of(context)
            .pushNamedAndRemoveUntil('/login', (route) => false);
      }
    } on AuthException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to log out right now. Please try again.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loggingOut = false);
      }
    }
  }

  void _showAccountSheet() {
    if (!mounted) return;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              bottom: MediaQuery.of(context).padding.bottom + 16,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5E7EB),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Quick actions',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Manage your session and quick preferences.',
                    style: TextStyle(color: Color(0xFF6B7280)),
                  ),
                  const SizedBox(height: 24),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0ECFF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.person_outline_rounded, color: Color(0xFF1E3A8A)),
                    ),
                    title: const Text(
                      'Account',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('View or update your profile soon'),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F3FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.notifications_none_rounded, color: Color(0xFF7C3AED)),
                    ),
                    title: const Text(
                      'Notification settings',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('Customize alerts (coming soon)'),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _loggingOut
                          ? null
                          : () {
                              Navigator.of(context).pop();
                              _handleLogout();
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      icon: _loggingOut
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : const Icon(Icons.logout_rounded),
                      label: Text(_loggingOut ? 'Signing out...' : 'Logout'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _handleNavTap(int index) {
    if (!mounted) return;
    if (index == 0) {
      return;
    } else if (index == 1) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => SensorsScreen(initialDevices: equipmentData),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile coming soon.')),
      );
    }
  }

  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 20,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: const Icon(Icons.storefront_rounded, color: Color(0xFF111827)),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Text(
                'My Store',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Sensor management',
                style: TextStyle(
                  color: Color(0xFF6B7280),
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
        _HeaderActionButton(
          icon: Icons.notifications_none_rounded,
          onTap: _openAlertHistory,
        ),
        const SizedBox(width: 12),
        _HeaderActionButton(
          icon: Icons.menu_rounded,
          onTap: _showAccountSheet,
        ),
      ],
    );
  }

  Widget _buildSensorReadingsSection(List<Map<String, dynamic>> devices) {
    final int total = devices.length;
    final List<Map<String, dynamic>> visibleDevices = devices.take(4).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Sensor readings ($total)',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Color(0xFF111827),
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('View all sensors coming soon.')),
                );
              },
              child: const Text('View all'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (visibleDevices.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              children: const [
                Icon(Icons.sensors_rounded, size: 42, color: Color(0xFFCBD5F5)),
                SizedBox(height: 12),
                Text(
                  'No sensor readings yet',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF4B5563),
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 6),
                Text(
                  'Connect a device to start monitoring temperature and humidity.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF9CA3AF)),
                ),
              ],
            ),
          )
        else
          Column(
            children: visibleDevices.map((device) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _SensorReadingTile(
                  data: device,
                  onTap: () => _openSensorDetail(device),
                  temperatureLabel: _formatSensorTemperature(device['currentTemp'] as double?),
                  humidityLabel: _formatSensorHumidity(device['humidity'] as double?),
                  updatedLabel: device['updated'] as String? ?? '-',
                  status: device['status'] as String? ?? 'Normal',
                ),
              );
            }).toList(),
          ),
      ],
    );
  }

  void _openSensorDetail(Map<String, dynamic> data) {
    final String devicePk = data['devicePk'] as String? ?? '';
    final String deviceId = data['deviceId'] as String? ?? '';
    final String name = data['name'] as String? ?? 'Device';
    final String location = data['location'] as String? ?? '-';
    final double currentTemp = (data['currentTemp'] as num?)?.toDouble() ?? 0;
    final double targetTemp = (data['targetMid'] as num?)?.toDouble() ?? currentTemp;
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

  String _formatSensorTemperature(double? celsius) {
    if (celsius == null || celsius.isNaN) return '—';
    final double fahrenheit = (celsius * 9 / 5) + 32;
    return '${fahrenheit.round()}°F';
  }

  String _formatSensorHumidity(double? humidity) {
    if (humidity == null || humidity.isNaN) return '—';
    return '${humidity.toStringAsFixed(1)}%';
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

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> devices = equipmentData;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FF),
      bottomNavigationBar: AppBottomNav(activeIndex: 0, onSelect: _handleNavTap),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await Future.wait([
              fetchDevices(),
              _refreshAlerts(),
            ]);
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(),
                const SizedBox(height: 24),
                if (_deviceError != null) ...[
                  _InlineErrorBanner(message: _deviceError!),
                  const SizedBox(height: 16),
                ],
                _buildActiveAlertsPanel(),
                const SizedBox(height: 24),
                _buildSensorReadingsSection(devices),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderActionButton extends StatelessWidget {
  const _HeaderActionButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 4,
      shadowColor: const Color(0x14000000),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, color: const Color(0xFF1F2937)),
        ),
      ),
    );
  }
}

class _InlineErrorBanner extends StatelessWidget {
  const _InlineErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, color: Color(0xFFB91C1C)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFFB91C1C),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorReadingTile extends StatelessWidget {
  const _SensorReadingTile({
    required this.data,
    required this.onTap,
    required this.temperatureLabel,
    required this.humidityLabel,
    required this.updatedLabel,
    required this.status,
  });

  final Map<String, dynamic> data;
  final VoidCallback onTap;
  final String temperatureLabel;
  final String humidityLabel;
  final String updatedLabel;
  final String status;

  bool get _isAlert => status.toLowerCase().contains('out');

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.only(top: 6),
                    decoration: BoxDecoration(
                      color: _isAlert ? const Color(0xFFDC2626) : const Color(0xFF2563EB),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          data['name'] as String? ?? 'Device',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF111827),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          data['location'] as String? ?? '-',
                          style: const TextStyle(
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'Temperature',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6B7280),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        temperatureLabel,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: _isAlert ? const Color(0xFFDC2626) : const Color(0xFF111827),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Humidity',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6B7280),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        humidityLabel,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111827),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(Icons.schedule_rounded, size: 16, color: Color(0xFF94A3B8)),
                  const SizedBox(width: 6),
                  Text(
                    updatedLabel,
                    style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 13,
                    ),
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

class _SnoozeOption {
  const _SnoozeOption({required this.label, required this.duration});

  final String label;
  final Duration? duration;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _SnoozeOption && other.label == label && other.duration == duration;
  }

  @override
  int get hashCode => Object.hash(label, duration?.inSeconds);
}

class ActiveAlertsPanel extends StatelessWidget {
  const ActiveAlertsPanel({
    super.key,
    required this.alerts,
    required this.isLoading,
    required this.errorMessage,
    required this.onRetry,
    required this.onSnooze,
    required this.onReviewAll,
    required this.snoozeBadge,
    required this.isSnoozeLoading,
    required this.relativeTimeBuilder,
  });

  final List<ActiveAlert> alerts;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback onRetry;
  final VoidCallback onSnooze;
  final VoidCallback onReviewAll;
  final String? snoozeBadge;
  final bool isSnoozeLoading;
  final String? Function(DateTime?) relativeTimeBuilder;

  @override
  Widget build(BuildContext context) {
    final bool hasAlerts = alerts.isNotEmpty;
    final bool hasError = errorMessage != null;
    final bool busy = isLoading;
    final Color borderColor = hasAlerts
        ? const Color(0xFFFFE0E0)
        : const Color(0xFFE2E8F0);

    String subtitle;
    if (busy) {
      subtitle = 'Checking devices...';
    } else if (hasError) {
      subtitle = errorMessage ?? 'Unable to refresh alerts';
    } else if (hasAlerts) {
      subtitle = '${alerts.length} device${alerts.length == 1 ? '' : 's'} require attention';
    } else {
      subtitle = 'All devices within range';
    }

    Widget content;
    if (busy) {
      content = const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (hasError) {
      content = _AlertErrorCard(message: errorMessage ?? 'Unable to refresh alerts', onRetry: onRetry);
    } else if (!hasAlerts) {
      content = const _AlertEmptyState();
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            alerts.length.toString(),
            style: const TextStyle(
              fontSize: 36,
              fontWeight: FontWeight.w800,
              color: Color(0xFFDC2626),
            ),
          ),
          const SizedBox(height: 12),
          Column(
            children: alerts.map((alert) {
              final String? relative = relativeTimeBuilder(alert.timestamp);
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _AlertListTile(
                  alert: alert,
                  relativeTime: relative,
                  onDismiss: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Resolve alert coming soon.')),
                    );
                  },
                ),
              );
            }).toList(),
          ),
        ],
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor),
        boxShadow: const [
          BoxShadow(
            color: Color(0x11000000),
            blurRadius: 20,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEBEB),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Active alerts',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(color: Color(0xFF6B7280)),
                    ),
                  ],
                ),
              ),
              _SnoozeButton(
                loading: isSnoozeLoading,
                label: snoozeBadge,
                onPressed: onSnooze,
              ),
            ],
          ),
          const SizedBox(height: 20),
          content,
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onReviewAll,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
              child: const Text('Review all alerts'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SnoozeButton extends StatelessWidget {
  const _SnoozeButton({required this.loading, required this.label, required this.onPressed});

  final bool loading;
  final String? label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: loading ? null : onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF2563EB),
        side: const BorderSide(color: Color(0xFFBFDBFE)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      ),
      child: loading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.snooze_outlined, size: 18),
                const SizedBox(width: 6),
                const Text('Snooze'),
                if (label != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      label!,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _AlertListTile extends StatelessWidget {
  const _AlertListTile({
    required this.alert,
    required this.relativeTime,
    required this.onDismiss,
  });

  final ActiveAlert alert;
  final String? relativeTime;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final bool tempCritical = _temperatureOutOfRange(alert);
    final bool humidityCritical = _humidityOutOfRange(alert);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4F4),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFFE0E0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      alert.deviceName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111827),
                      ),
                    ),
                    if ((alert.locationName ?? '').isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        alert.locationName!,
                        style: const TextStyle(color: Color(0xFF6B7280)),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded),
                color: const Color(0xFFEF4444),
                onPressed: onDismiss,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _AlertMetricChip(
                  label: 'Temperature',
                  value: _formatTemperature(alert.temperatureF),
                  critical: tempCritical,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _AlertMetricChip(
                  label: 'Humidity',
                  value: _formatHumidity(alert.humidityPct),
                  critical: humidityCritical,
                ),
              ),
            ],
          ),
          if (alert.alertMessages.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: alert.alertMessages
                  .map((msg) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFE4E6),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          msg,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFB91C1C),
                          ),
                        ),
                      ))
                  .toList(),
            ),
          ],
          if (relativeTime != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.schedule_rounded, size: 16, color: Color(0xFF94A3B8)),
                const SizedBox(width: 6),
                Text(
                  relativeTime!,
                  style: const TextStyle(color: Color(0xFF94A3B8)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AlertMetricChip extends StatelessWidget {
  const _AlertMetricChip({
    required this.label,
    required this.value,
    required this.critical,
  });

  final String label;
  final String value;
  final bool critical;

  @override
  Widget build(BuildContext context) {
    final Color color = critical ? const Color(0xFFDC2626) : const Color(0xFF1F2937);
    final Color background = critical ? const Color(0xFFFFEBEB) : const Color(0xFFF1F5F9);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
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
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertErrorCard extends StatelessWidget {
  const _AlertErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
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

class _AlertEmptyState extends StatelessWidget {
  const _AlertEmptyState();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F7FF),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: const [
          Icon(Icons.check_circle, color: Color(0xFF10B981)),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'No active alerts right now. Everything looks good!',
              style: TextStyle(color: Color(0xFF1F2937)),
            ),
          ),
        ],
      ),
    );
  }
}

bool _temperatureOutOfRange(ActiveAlert alert) {
  final double? value = alert.temperatureF;
  final double? min = alert.thresholds?.temperatureMinF;
  final double? max = alert.thresholds?.temperatureMaxF;
  if (value == null || min == null || max == null) return false;
  return value < min || value > max;
}

bool _humidityOutOfRange(ActiveAlert alert) {
  final double? value = alert.humidityPct;
  final double? min = alert.thresholds?.humidityMinPct;
  final double? max = alert.thresholds?.humidityMaxPct;
  if (value == null || min == null || max == null) return false;
  return value < min || value > max;
}

String _formatTemperature(double? value) {
  if (value == null || value.isNaN) return '—';
  return '${value.toStringAsFixed(1)}°F';
}

String _formatHumidity(double? value) {
  if (value == null || value.isNaN) return '—';
  return '${value.toStringAsFixed(1)}%';
}
