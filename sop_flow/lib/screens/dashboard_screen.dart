import 'package:flutter/material.dart';

import 'board/board_screen.dart';
import 'review_screen.dart';

/// 双维看板：精力·番茄（单日精力曲线 + 番茄卡片流）与 问题·复盘（问题闭环池 + 复盘瀑布流）。
class DashboardScreen extends StatelessWidget {
  final ValueNotifier<int> segment;
  const DashboardScreen({super.key, required this.segment});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('双维看板')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: ValueListenableBuilder<int>(
              valueListenable: segment,
              builder: (context, value, _) => SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                    value: 0,
                    label: Text('精力·番茄'),
                    icon: Icon(Icons.show_chart, size: 18),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text('问题·复盘'),
                    icon: Icon(Icons.warning_amber_rounded, size: 18),
                  ),
                ],
                selected: {value},
                onSelectionChanged: (s) => segment.value = s.first,
              ),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<int>(
              valueListenable: segment,
              builder: (context, value, _) =>
                  value == 0 ? const BoardScreen() : const ReviewScreen(),
            ),
          ),
        ],
      ),
    );
  }
}
