import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/mypulse_models.dart';

class MyPulseAnalyticsSection extends StatefulWidget {
  final List<TransactionItem> debits;
  final bool isWideScreen;
  final NumberFormat inrFormat;

  const MyPulseAnalyticsSection({
    super.key,
    required this.debits,
    required this.isWideScreen,
    required this.inrFormat,
  });

  @override
  State<MyPulseAnalyticsSection> createState() =>
      _MyPulseAnalyticsSectionState();
}

class _MyPulseAnalyticsSectionState extends State<MyPulseAnalyticsSection> {
  int _touchedPieIndex = -1;
  int _touchedBarIndex = -1;

  static const List<Color> _palette = [
    Color(0xFF0D9488),
    Color(0xFF4F46E5),
    Color(0xFFF59E0B),
    Color(0xFF10B981),
    Color(0xFF0EA5E9),
    Color(0xFFEC4899),
  ];

  static const List<String> _modes = [
    'UPI',
    'Credit Card',
    'Debit Card',
    'NetBanking',
    'AutoPay',
  ];

  static const List<String> _shortModes = [
    'UPI',
    'Credit',
    'Debit',
    'NetBank',
    'AutoPay',
  ];

  @override
  Widget build(BuildContext context) {
    final pieCard = _buildCategoryPieCard(context);
    final barCard = _buildPaymentModeBarCard(context);

    if (widget.isWideScreen) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: pieCard),
          const SizedBox(width: 12),
          Expanded(child: barCard),
        ],
      );
    }

    return Column(
      children: [
        pieCard,
        const SizedBox(height: 12),
        barCard,
      ],
    );
  }

  Widget _buildCategoryPieCard(BuildContext context) {
    final Map<String, double> totals = {};
    for (final tx in widget.debits) {
      totals[tx.category] = (totals[tx.category] ?? 0) + tx.amount;
    }
    final entries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final grandTotal = entries.fold<double>(0, (s, e) => s + e.value);

    final activeEntry =
        (_touchedPieIndex >= 0 && _touchedPieIndex < entries.length)
            ? entries[_touchedPieIndex]
            : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Spending by Category',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold)),
                    Text('Tap a slice to inspect share',
                        style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                ),
                if (activeEntry != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.teal.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${activeEntry.key}: ${widget.inrFormat.format(activeEntry.value)}',
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (entries.isEmpty || grandTotal <= 0)
              const SizedBox(
                height: 180,
                child: Center(
                  child: Text('No expense data for selected filter',
                      style: TextStyle(color: Colors.grey, fontSize: 12)),
                ),
              )
            else ...[
              SizedBox(
                height: 190,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    PieChart(
                      PieChartData(
                        pieTouchData: PieTouchData(
                          touchCallback: (event, response) {
                            setState(() {
                              if (!event.isInterestedForInteractions ||
                                  response == null ||
                                  response.touchedSection == null) {
                                _touchedPieIndex = -1;
                                return;
                              }
                              _touchedPieIndex = response
                                  .touchedSection!.touchedSectionIndex;
                            });
                          },
                        ),
                        borderData: FlBorderData(show: false),
                        sectionsSpace: 2,
                        centerSpaceRadius: 46,
                        sections: List.generate(entries.length, (i) {
                          final isTouched = i == _touchedPieIndex;
                          final val = entries[i].value;
                          final pct = ((val / grandTotal) * 100).round();
                          return PieChartSectionData(
                            color: _palette[i % _palette.length],
                            value: val,
                            title: pct >= 8 ? '$pct%' : '',
                            radius: isTouched ? 52 : 44,
                            titleStyle: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          );
                        }),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          activeEntry != null
                              ? '${((activeEntry.value / grandTotal) * 100).toStringAsFixed(0)}%'
                              : 'Total',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.grey),
                        ),
                        Text(
                          widget.inrFormat.format(
                            activeEntry != null
                                ? activeEntry.value
                                : grandTotal,
                          ),
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: List.generate(entries.length, (i) {
                  final color = _palette[i % _palette.length];
                  return GestureDetector(
                    onTap: () => setState(() {
                      _touchedPieIndex = _touchedPieIndex == i ? -1 : i;
                    }),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '${entries[i].key} (${widget.inrFormat.format(entries[i].value)})',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: _touchedPieIndex == i
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentModeBarCard(BuildContext context) {
    final values = _modes.map((m) {
      return widget.debits
          .where((t) => t.mode.toLowerCase() == m.toLowerCase())
          .fold<double>(0, (s, t) => s + t.amount);
    }).toList();

    final maxVal = values.fold<double>(0, (m, v) => v > m ? v : m);
    final chartMaxY = maxVal > 0 ? maxVal * 1.25 : 1000.0;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelColor = isDark ? Colors.grey.shade400 : Colors.grey.shade700;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Spending by Payment Mode',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            const Text('Tap or drag across bars for exact totals',
                style: TextStyle(fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 18),
            SizedBox(
              height: 215,
              child: BarChart(
                BarChartData(
                  maxY: chartMaxY,
                  alignment: BarChartAlignment.spaceAround,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (value) => FlLine(
                      color: Colors.grey.withOpacity(0.18),
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  barTouchData: BarTouchData(
                    touchCallback: (event, response) {
                      setState(() {
                        if (!event.isInterestedForInteractions ||
                            response == null ||
                            response.spot == null) {
                          _touchedBarIndex = -1;
                          return;
                        }
                        _touchedBarIndex =
                            response.spot!.touchedBarGroupIndex;
                      });
                    },
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => const Color(0xFF0F172A),
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        return BarTooltipItem(
                          '${_modes[group.x]}\n${widget.inrFormat.format(rod.toY)}',
                          const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        );
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 42,
                        getTitlesWidget: (value, meta) {
                          if (value == 0) {
                            return Text('₹0',
                                style:
                                    TextStyle(fontSize: 10, color: labelColor));
                          }
                          final k = value >= 1000
                              ? '₹${(value / 1000).toStringAsFixed(0)}k'
                              : '₹${value.toInt()}';
                          return Text(k,
                              style:
                                  TextStyle(fontSize: 10, color: labelColor));
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (value, meta) {
                          final idx = value.toInt();
                          if (idx < 0 || idx >= _shortModes.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              _shortModes[idx],
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: _touchedBarIndex == idx
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: labelColor,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: List.generate(_modes.length, (i) {
                    final isTouched = i == _touchedBarIndex;
                    return BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: values[i],
                          width: 20,
                          color: isTouched
                              ? const Color(0xFF4F46E5)
                              : const Color(0xFF0D9488),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                          backDrawRodData: BackgroundBarChartRodData(
                            show: true,
                            toY: chartMaxY,
                            color: Colors.teal.withOpacity(0.06),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
