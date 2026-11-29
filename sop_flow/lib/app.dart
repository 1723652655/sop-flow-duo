import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'providers/pomodoro_store.dart';
import 'providers/sop_store.dart';
import 'providers/timer_controller.dart';
import 'screens/home_screen.dart';
import 'theme/app_theme.dart';

class SopFlowApp extends StatelessWidget {
  const SopFlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SopStore()..init()),
        ChangeNotifierProvider(create: (_) => PomodoroStore()..init()),
        ChangeNotifierProvider(create: (_) => TimerController()),
      ],
      child: _FocusAutoSettleBinder(
        child: MaterialApp(
          title: 'SOP Flow',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: const HomeScreen(),
        ),
      ),
    );
  }
}

/// 自然到点事件绑定的 App 壳。
///
/// 历史职责是直接调 `PomodoroStore.autoSettleCompletedFocus` 自动落库；
/// 现改为仅把 TimerController 的 [TimerController.onNaturalFocusComplete]
/// 接入全局监听入口，落库分流交由专注页 / 全局弹窗按情况 A/B/C 处理。
class _FocusAutoSettleBinder extends StatefulWidget {
  final Widget child;
  const _FocusAutoSettleBinder({required this.child});

  @override
  State<_FocusAutoSettleBinder> createState() => _FocusAutoSettleBinderState();
}

class _FocusAutoSettleBinderState extends State<_FocusAutoSettleBinder> {
  TimerController? _timer;

  @override
  void initState() {
    super.initState();
    _timer = context.read<TimerController>();
    _timer!.onNaturalFocusComplete = _onNaturalFocusComplete;
  }

  /// 倒计时自然归零：TimerController 已冻结计时并持有 pendingSettlement。
  /// App 壳不再直接落库；结算交由专注页 / 全局弹窗按情况 A/B/C 处理。
  void _onNaturalFocusComplete(FocusCompletion completion) {
    // 事件已由 Controller 标记（pendingSettlement），此处仅保留全局监听入口。
  }

  @override
  void dispose() {
    _timer?.onNaturalFocusComplete = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
