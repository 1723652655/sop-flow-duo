// 输入: 执行记录变更后的 sessionId。
// 输出: 通知所有订阅者按 sessionId 重算外层 Session 聚合（精力/舒适度）。
// 状态文件: 无（纯内存广播单例，不落盘）。
// 调用方: SopStore.updateRecord 触发；PomodoroStore.init 订阅、dispose 退订。
// 已知坑: 广播期间再次收到通知只入 pending，本轮结束后逐个重放；单 listener 失败必须吞掉，不能阻断其他订阅者；sessionId 为空直接忽略。
typedef SessionAggregateListener = Future<void> Function(String sessionId);

class SessionSync {
  SessionSync._();

  static final SessionSync instance = SessionSync._();

  final List<SessionAggregateListener> _listeners = [];
  final Set<String> _pending = <String>{};
  bool _broadcasting = false;

  /// 当前是否处于广播过程中（测试 / 调试可读）。
  bool get isBroadcasting => _broadcasting;

  /// 订阅 session 聚合重算；同一监听函数重复订阅只保留一份。
  void addListener(SessionAggregateListener listener) {
    if (!_listeners.contains(listener)) _listeners.add(listener);
  }

  /// 取消订阅；Store 在 dispose 中必须调用，避免测试 / 页面切换后残留。
  void removeListener(SessionAggregateListener listener) {
    _listeners.remove(listener);
  }

  /// 执行记录写操作提交后调用，逐个等待订阅者完成聚合重算。
  ///
  /// 防重入：广播期间再次收到通知时只把 sessionId 放入 pending，
  /// 当前轮所有 listener 完成后逐个重放，避免递归广播。
  Future<void> notifyChanged(String sessionId) async {
    if (sessionId.isEmpty) return;
    _pending.add(sessionId);
    if (_broadcasting) return;

    _broadcasting = true;
    try {
      while (_pending.isNotEmpty) {
        final batch = _pending.toList();
        _pending.clear();
        for (final id in batch) {
          for (final listener
              in List<SessionAggregateListener>.of(_listeners)) {
            try {
              await listener(id);
            } catch (_) {
              // 单个订阅者重算失败不应阻断其余订阅者。
            }
          }
        }
      }
    } finally {
      _broadcasting = false;
    }
  }
}
