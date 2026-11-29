import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../models/session.dart';
import '../../theme/app_colors.dart';

/// 当日 24h 专注度 & 舒适度走势图（双序列）。
/// 专注度覆盖全部会话；舒适度仅覆盖 comfortScore 非空的会话。
class EnergyChart extends StatelessWidget {
  final List<Session> sessions;

  const EnergyChart({super.key, required this.sessions});

  double _xOf(Session s) => s.endTime.hour + s.endTime.minute / 60.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (sessions.isEmpty) {
      return SizedBox(
        height: 180,
        child: Center(
          child: Text(
            '当日暂无采样点，开始一个番茄吧',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }

    final sorted = List.of(sessions)
      ..sort((a, b) => a.endTime.compareTo(b.endTime));
    final energySpots = sorted
        .map((s) => FlSpot(_xOf(s), s.energyScore.toDouble()))
        .toList();
    final comfortSorted = sorted.where((s) => s.comfortScore != null).toList();
    final comfortSpots = comfortSorted
        .map((s) => FlSpot(_xOf(s), s.comfortScore!.toDouble()))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: const [
            _LegendDot(color: AppColors.primary, label: '专注度'),
            SizedBox(width: 16),
            _LegendDot(color: Colors.teal, label: '舒适度'),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 180,
          child: LineChart(
            LineChartData(
              minX: 0,
              maxX: 24,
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
                    interval: 6,
                    reservedSize: 24,
                    getTitlesWidget: (value, meta) {
                      final h = value.toInt();
                      if (h % 6 != 0) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '${h.toString().padLeft(2, '0')}:00',
                          style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant),
                        ),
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
                    final hour = spot.x;
                    final h = hour.toInt();
                    final m = ((hour - h) * 60).toInt();
                    final label = spot.barIndex == 0 ? '专注度' : '舒适度';
                    return LineTooltipItem(
                      '$label ${spot.y.toInt()}\n'
                      '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}',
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
                  curveSmoothness: 0.25,
                  preventCurveOverShooting: true,
                  color: AppColors.primary,
                  barWidth: 2.5,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, barData, index) =>
                        FlDotCirclePainter(
                      radius: 4,
                      color: AppColors.primary,
                      strokeWidth: 2,
                      strokeColor: Colors.white,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    color: AppColors.primary.withValues(alpha: 0.06),
                  ),
                ),
                LineChartBarData(
                  spots: comfortSpots,
                  isCurved: true,
                  curveSmoothness: 0.25,
                  preventCurveOverShooting: true,
                  color: Colors.teal,
                  barWidth: 2.5,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, barData, index) =>
                        FlDotCirclePainter(
                      radius: 4,
                      color: Colors.teal,
                      strokeWidth: 2,
                      strokeColor: Colors.white,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    color: Colors.teal.withValues(alpha: 0.06),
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
