import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/endpoints.dart';
import '../state/session.dart';
import 'notification_service.dart';

/// 众测通知 → 系统通知栏。
///
/// 机制：App 启动、以及从后台切回来时拉一次 `/beta-api/notices`，
/// 跟上一次看到的「最新时间」比，比它新的未读通知就弹成系统通知。
///
/// 这条链路是**本地通知**，不是远程推送：
/// App 被用户从最近任务里划掉、或者系统把进程回收之后，这里是不会跑的。
/// 要做到「App 没开也能收到」，得接厂商推送通道（小米 / 华为 / OPPO / vivo）
/// 或者自建长连接 —— 那是另一件事，见 README「通知」一节。
class NoticeWatcher {
  NoticeWatcher._();

  static const String _lastTimeKey = 'beta.notice.lastTime';
  static const String _askedKey = 'beta.notice.asked';

  static bool _running = false;

  /// 首次安装时问一次通知权限；之后不再打扰（用户拒绝了就尊重）
  static Future<void> ensurePermissionAsked() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_askedKey) ?? false) return;
    await NotificationService.request();
    await prefs.setBool(_askedKey, true);
  }

  /// 拉一次通知，比上次新的就弹出来。
  ///
  /// [askPermission] 为 true 时，没权限会趁机要一次（启动时用）；
  /// 从后台切回来时传 false，别反复弹权限框。
  static Future<void> check({bool askPermission = false}) async {
    if (_running) return;
    if (!Session.instance.isLoggedIn) return;
    _running = true;
    try {
      final feed = await BetaApi.notices();
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt(_lastTimeKey);
      final newest = feed.items.isEmpty ? null : feed.items.first.time;

      // 第一次运行：只记基线。否则老用户一装就看到一屏历史通知。
      if (last == null) {
        if (newest != null) await prefs.setInt(_lastTimeKey, newest);
        return;
      }

      final fresh = feed.items.where((n) => !n.read && n.time > last).toList();
      if (fresh.isEmpty) {
        if (newest != null && newest > last) {
          await prefs.setInt(_lastTimeKey, newest);
        }
        return;
      }

      var allowed = await NotificationService.status();
      if (!allowed && askPermission) allowed = await NotificationService.request();

      if (allowed) {
        // 一次最多弹 3 条，多了就合并成一条汇总，避免刷屏
        final shown = fresh.take(3).toList().reversed.toList();
        for (final n in shown) {
          await NotificationService.show(
            id: n.id.hashCode & 0x7fffffff,
            title: n.title.isEmpty ? '众测通知' : n.title,
            body: n.content,
          );
        }
        final rest = fresh.length - shown.length;
        if (rest > 0) {
          await NotificationService.show(
            id: 90001,
            title: '还有 $rest 条众测通知',
            body: '打开 App 查看完整内容',
          );
        }
      }

      if (newest != null) await prefs.setInt(_lastTimeKey, newest);
    } catch (e) {
      // 网络抖动不打扰用户，下次切回来再试
      debugPrint('检查众测通知失败：$e');
    } finally {
      _running = false;
    }
  }
}
