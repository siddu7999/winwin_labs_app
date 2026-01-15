import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:winwin_labs_app/models/telemetry_point.dart';

class TelemetryLogScreen extends StatefulWidget {
  const TelemetryLogScreen({super.key, required this.deviceName, required this.entries});

  final String deviceName;
  final List<TelemetryPoint> entries;

  @override
  State<TelemetryLogScreen> createState() => _TelemetryLogScreenState();
}

class _TelemetryLogScreenState extends State<TelemetryLogScreen> {
  int _filterIndex = 0;

  @override
  Widget build(BuildContext context) {
    final List<TelemetryPoint> filtered = _filteredEntries();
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
        title: Text(
          '${widget.deviceName} log',
          style: const TextStyle(
            color: Color(0xFF111827),
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildFilterChips(),
            const SizedBox(height: 20),
            Expanded(
              child: filtered.isEmpty
                  ? const _EmptyLogState()
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final TelemetryPoint point = filtered[index];
                        final DateTime localTs = point.timestamp.toLocal();
                        final String timeLabel = DateFormat('MMM d • h:mm a').format(localTs);
                        final bool outOfRange = point.status == TelemetryStatus.alert;
                        return Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: outOfRange ? const Color(0xFFFFE0E0) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: outOfRange ? const Color(0xFFFFE4E6) : const Color(0xFFEFF4FF),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  outOfRange ? Icons.warning_amber_rounded : Icons.thermostat_rounded,
                                  color: outOfRange ? const Color(0xFFDC2626) : const Color(0xFF2563EB),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${point.temperatureF.toStringAsFixed(1)}°F',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF111827),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      timeLabel,
                                      style: const TextStyle(color: Color(0xFF6B7280)),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                point.status.label,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: outOfRange ? const Color(0xFFDC2626) : const Color(0xFF047857),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChips() {
    const filters = ['All', 'Within range', 'Alerts'];
    return Wrap(
      spacing: 8,
      children: List.generate(filters.length, (index) {
        final bool selected = _filterIndex == index;
        return ChoiceChip(
          label: Text(filters[index]),
          selected: selected,
          onSelected: (value) {
            if (value) {
              setState(() => _filterIndex = index);
            }
          },
          showCheckmark: false,
          selectedColor: const Color(0xFF2563EB),
          backgroundColor: const Color(0xFFEFF4FF),
          labelStyle: TextStyle(
            color: selected ? Colors.white : const Color(0xFF1F2937),
            fontWeight: FontWeight.w600,
          ),
        );
      }),
    );
  }

  List<TelemetryPoint> _filteredEntries() {
    switch (_filterIndex) {
      case 1:
        return widget.entries
            .where((entry) => entry.status == TelemetryStatus.ok)
            .toList();
      case 2:
        return widget.entries
            .where((entry) => entry.status == TelemetryStatus.alert)
            .toList();
      default:
        return widget.entries;
    }
  }
}

class _EmptyLogState extends StatelessWidget {
  const _EmptyLogState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: const [
          Icon(Icons.bar_chart_rounded, size: 48, color: Color(0xFFCBD5F5)),
          SizedBox(height: 12),
          Text(
            'No telemetry entries yet',
            style: TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF4B5563)),
          ),
          SizedBox(height: 6),
          Text(
            'Once readings are collected, they will appear here.',
            style: TextStyle(color: Color(0xFF9CA3AF)),
          ),
        ],
      ),
    );
  }
}
