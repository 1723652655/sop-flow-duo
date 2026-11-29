import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/sop_store.dart';
import '../theme/app_colors.dart';
import 'dashboard_screen.dart';
import 'library_screen.dart';
import 'settings/settings_screen.dart';
import 'today_screen.dart';

/// 底部导航主框架：四个一级 Tab 常驻（IndexedStack 保活）。
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;
  final ValueNotifier<int> _dashboardSegment = ValueNotifier<int>(0);

  @override
  void dispose() {
    _dashboardSegment.dispose();
    super.dispose();
  }

  /// 从「执行舱」跳转「双维看板」的「问题·复盘」维度。
  void _openReview() {
    setState(() => _index = 2);
    _dashboardSegment.value = 1;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SopStore>();
    if (!store.initialized) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          TodayScreen(onOpenReview: _openReview),
          const LibraryScreen(),
          DashboardScreen(segment: _dashboardSegment),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.rocket_launch_outlined),
            selectedIcon: Icon(Icons.rocket_launch),
            label: '执行舱',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'SOP 库',
          ),
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: '双维看板',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '数据与设置',
          ),
        ],
      ),
    );
  }
}
