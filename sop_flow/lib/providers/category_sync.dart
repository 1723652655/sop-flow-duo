/// 共享 categories 表的轻量变更广播（单例，等价于 ChangeNotifier）。
///
/// SOP 与番茄两条线读写同一张 categories 表，但各自维护内存缓存。
/// 任一侧分类写操作**事务提交后**调用 [notifyChanged]，由本广播统一通知
/// 所有订阅者从数据库重载分类缓存，避免在 UI 层手工互调 Store。
///
/// 防重入：广播期间再次收到写通知时只置 pending，待本轮订阅者全部
/// 完成后合并重放，避免无限递归。重载本身只读数据库，不再触发广播。
typedef CategoryChangeListener = Future<void> Function();

class CategorySync {
  CategorySync._();

  static final CategorySync instance = CategorySync._();

  final List<CategoryChangeListener> _listeners = [];
  bool _broadcasting = false;
  bool _pending = false;

  /// 当前是否处于广播过程中（测试 / 调试可读）。
  bool get isBroadcasting => _broadcasting;

  /// 订阅分类变更；同一监听函数重复订阅只保留一份。
  void addListener(CategoryChangeListener listener) {
    if (!_listeners.contains(listener)) _listeners.add(listener);
  }

  /// 取消订阅；Store 在 dispose 中必须调用，避免测试 / 页面切换后残留。
  void removeListener(CategoryChangeListener listener) {
    _listeners.remove(listener);
  }

  /// 分类写操作事务提交后调用，逐个等待订阅者完成缓存重载。
  ///
  /// 注意：必须在 `await db.transaction(...)` 返回之后调用，
  /// 不要在事务内部或提交前触发，避免其他 Store 读到未提交数据。
  Future<void> notifyChanged() async {
    if (_broadcasting) {
      // 广播过程中再次收到写通知：合并到本轮结束后重放。
      _pending = true;
      return;
    }
    _broadcasting = true;
    try {
      do {
        _pending = false;
        for (final listener in List<CategoryChangeListener>.of(_listeners)) {
          try {
            await listener();
          } catch (_) {
            // 单个订阅者重载失败不应阻断其余 Store 同步。
          }
        }
      } while (_pending);
    } finally {
      _broadcasting = false;
    }
  }
}
