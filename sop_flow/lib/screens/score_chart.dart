import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/execution_record.dart';
import '../theme/app_colors.dart';
import '../utils/format_utils.dart';

/// 近 N 次执行分数平滑折线图（Y 轴固定 1~5，低分节点红色高亮）。
class ScoreChart extends StatelessWidget {
  /// 按时间升序（旧 → 新）的执行记录。
  final List<ExecutionRecord> records;
  const ScoreChart({super.key, required this.records});

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) {
      return const SizedBox(
        height: 180,
        child: Center(
          child: Text(
            '暂无执行数据',
            style: TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
        ),
      );
    }

    final spots = <FlSpot>[
      for (var i = 0; i < records.length; i++)
        FlSpot(i.toDouble(), records[i].score),
    ];

    final maxX = (records.length - 1).toDouble();

    return SizedBox(
      height: 200,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: maxX,
          minY: 1,
          maxY: 5,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: 1,
            getDrawingHorizontalLine: (v) => FlLine(
              color: AppColors.border,
              strokeWidth: 1,
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                interval: 1,
                getTitlesWidget: (value, meta) => Text(
                  value.toInt().toString(),
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 11),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 26,
                interval: 1,
                getTitlesWidget: (value, meta) => Text(
                  '${value.toInt() + 1}',
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 10),
                ),
              ),
            ),
          ),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              HorizontalLine(
                y: 3,
                color: AppColors.red.withValues(alpha: 0.35),
                strokeWidth: 1,
                dashArray: [4, 4],
              ),
            ],
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipItems: (touched) => touched.map((s) {
                final idx = s.x.toInt().clamp(0, records.length - 1);
                final r = records[idx];
                return LineTooltipItem(
                  '${r.versionNumber} · ${formatScore(r.score)} 分\n'
                  '${dateTimeToShort(r.executedAt)}',
                  const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                );
              }).toList(),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.3,
              color: AppColors.primary,
              barWidth: 2.5,
              dotData: FlDotData(
                show: true,
                getDotPainter: (spot, percent, barData, index) {
                  final color = spot.y <= 3.0
                      ? AppColors.red
                      : AppColors.primary;
                  return FlDotCirclePainter(
                    radius: 4,
                    color: color,
                    strokeWidth: 2,
                    strokeColor: Colors.white,
                  );
                },
              ),
              belowBarData: BarAreaData(
                show: true,
                color: AppColors.primary.withValues(alpha: 0.06),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
