import 'package:flutter/material.dart';

/// 统一底部弹层入口（半屏、可随键盘/内容伸缩）。
Future<T?> openSheet<T>(BuildContext context, Widget child) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => child,
  );
}
