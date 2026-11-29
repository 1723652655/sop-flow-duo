import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:vibration/vibration.dart';

/// 到点通知与震动服务（v1.1）。
///
/// 负责：高优先级通知渠道、系统级定时通知（锁屏/后台必达）、前台强震动。
/// 仅在 Android/iOS 上生效，桌面端静默跳过（避免运行时报 MissingPluginException）。
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const _focusChannelId = 'focus_complete_channel';
  static const _focusNotificationId = 1001;

  /// 一段明显的“长震动”节奏：[等待0ms, 震500ms, 停200ms, 震500ms, 停200ms, 震800ms]。
  static final Int64List _vibrationPattern =
      Int64List.fromList([0, 500, 200, 500, 200, 800]);

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  bool get _isMobile => Platform.isAndroid || Platform.isIOS;

  /// 初始化时区库、插件、通知渠道，并请求 Android 13+ 通知权限与精准闹钟权限。
  Future<void> init() async {
    if (!_isMobile) return;

    tzdata.initializeTimeZones();

    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(settings: initSettings);

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(
      AndroidNotificationChannel(
        _focusChannelId,
        '番茄钟完成提醒',
        description: '专注倒计时到点提醒',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        vibrationPattern: _vibrationPattern,
      ),
    );

    // Android 13+ 通知权限（Android 12+ 的精准闹钟权限由清单中的
    // SCHEDULE_EXACT_ALARM / USE_EXACT_ALARM 覆盖，无需额外弹窗）。
    await android?.requestNotificationsPermission();

    _initialized = true;
  }

  /// 在 [targetEndTime] 设定一条系统级定时通知（绝对时刻，锁屏/后台到点必达）。
  Future<void> scheduleFocusComplete({
    required DateTime targetEndTime,
    required String categoryName,
    required int durationMin,
  }) async {
    if (!_isMobile) return;
    if (!_initialized) await init();
    if (!_initialized) return;

    // zonedSchedule 只关心 TZDateTime 代表的“瞬间”，用 UTC 承载绝对时间戳最稳妥。
    final scheduledDate = tz.TZDateTime.fromMillisecondsSinceEpoch(
      tz.UTC,
      targetEndTime.millisecondsSinceEpoch,
    );

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _focusChannelId,
        '番茄钟完成提醒',
        channelDescription: '专注倒计时到点提醒',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        vibrationPattern: _vibrationPattern,
      ),
    );

    try {
      await _plugin.zonedSchedule(
        id: _focusNotificationId,
        title: '🍅 专注完成！',
        body: '$durationMin分钟【$categoryName】已结束，快来记录此刻的精力水位与体感标签吧',
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (_) {
      // 通知调度失败不影响计时主流程。
    }
  }

  /// 取消全部已调度的通知（放弃 / 提前结算 / 重置时调用，防止幽灵响铃）。
  Future<void> cancelAll() async {
    if (!_isMobile) return;
    await _plugin.cancelAll();
  }

  /// 前台强震动（App 前台自然倒计时归零时触发，通知已被取消）。
  Future<void> vibrate() async {
    if (!_isMobile) return;
    try {
      await Vibration.vibrate(pattern: [0, 500, 200, 500, 200, 800]);
    } catch (_) {
      // 个别设备不支持自定义震动波形时静默降级，不影响主流程。
    }
  }
}
