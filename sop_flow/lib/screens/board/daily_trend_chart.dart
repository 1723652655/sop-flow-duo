import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../models/session.dart';
import '../../theme/app_colors.dart';

/// 按日平均专注度 & 舒适度趋势图（双折线，跨日期）。
/// 舒适度序列跳过当日无 comfortScore 数据的天。
class DailyTrendChart extends StatelessWidget {
  final List<Session> allSessions;

  const DailyTrendChart({super.key, required this.allSessions});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (allSessions.isEmpty) {
      return SizedBox(
        height: 180,
        child: Center(
          child: Text('暂无历史数据',
              style: TextStyle(color: scheme.onSurfaceVariant)),
        ),
      );
    }

    final byDate = <String, List<Session>>{};
    for (final s in allSessions) {
      byDate.putIfAbsent(s.dateStr, () => []).add(s);
    }
    final dates = byDate.keys.toList()..sort();

    final energySpots = <FlSpot>[];
    final comfortSpots = <FlSpot>[];
    for (var i = 0; i < dates.length; i++) {
      final list = byDate[dates[i]]!;
      final eAvg = list
              .map((s) => s.energyScore)
              .reduce((a, b) => a + b) /
          list.length;
      energySpots.add(FlSpot(i.toDouble(), eAvg));
      final cList = list.where((s) => s.comfortScore != null).toList();
      if (cList.isNotEmpty) {
        final cAvg =
            cList.map((s) => s.comfortScore!).reduce((a, b) => a + b) /
                cList.length;
        comfortSpots.add(FlSpot(i.toDouble(), cAvg));
      }
    }

    final maxX = (dates.length - 1).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: const [
            _LegendDot(color: AppColors.primary, label: '平均专注度'),
            SizedBox(width: 16),
            _LegendDot(color: Colors.teal, label: '平均舒适度'),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 180,
          child: LineChart(
            LineChartData(
              minX: 0,
              maxX: maxX < 1 ? 1 : maxX,
              minY: 1,
              maxY: 5,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: 1,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: scheme.outlineVariant.withValues(alpha: 0.35),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false)),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: 1,
                    reservedSize: 26,
                    getTitlesWidget: (value, meta) {
                      final v = value.toInt();
                      if (v < 1 || v > 5) return const SizedBox.shrink();
                      return Text('$v',
                          style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant));
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: 1,
                    reservedSize: 24,
                    getTitlesWidget: (value, meta) {
                      final i = value.toInt();
                      if (i < 0 || i >= dates.length) {
                        return const SizedBox.shrink();
                      }
                      final d = dates[i];
                      final label = d.length >= 5 ? d.substring(5) : d;
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(label,
                            style: TextStyle(
                                fontSize: 10,
                                color: scheme.onSurfaceVariant)),
                      );
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (spot) => spot.barIndex == 0
                      ? AppColors.primary
                      : Colors.teal,
                  getTooltipItems: (touchedSpots) =>
                      touchedSpots.map((spot) {
                    final i = spot.x.toInt().clamp(0, dates.length - 1);
                    final label =
                        spot.barIndex == 0 ? '平均专注度' : '平均舒适度';
                    return LineTooltipItem(
                      '$label ${spot.y.toStringAsFixed(1)}\n${dates[i]}',
                      const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    );
                  }).toList(),
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: energySpots,
                  isCurved: true,
                  curveSmoothness: 0.3,
                  color: AppColors.primary,
                  barWidth: 2.5,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, barData, index) =>
                        FlDotCirclePainter(
                      radius: 3.5,
                      color: AppColors.primary,
                      strokeWidth: 1.5,
                      strokeColor: Colors.white,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    color: AppColors.primary.withValues(alpha: 0.05),
                  ),
                ),
                LineChartBarData(
                  spots: comfortSpots,
                  isCurved: true,
                  curveSmoothness: 0.3,
                  color: Colors.teal,
                  barWidth: 2.5,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, barData, index) =>
                        FlDotCirclePainter(
                      radius: 3.5,
                      color: Colors.teal,
                      strokeWidth: 1.5,
                      strokeColor: Colors.white,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    color: Colors.teal.withValues(alpha: 0.05),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label,
            style: const TextStyle(
                fontSize: 12, color: AppColors.textSecondary)),
      ],
    );
  }
}
