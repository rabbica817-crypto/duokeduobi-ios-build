import 'dart:async';
import 'dart:io' show Platform;

import '../api/config.dart';
import '../api/testserver_api.dart';

/// 测试服在线心跳。
///
/// 只在测试构建、且当前账号已通过白名单校验后启动；每 30 秒向测试服上报一次
/// 平台与最后活跃时间，后台按 2 分钟窗口判断在线/离线。
class PresenceReporter {
  PresenceReporter._();

  static Timer? _timer;
  static bool _started = false;

  static String get _platform {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return 'other';
  }

  static void start() {
    if (!ApiConfig.testMode || _started) return;
    _started = true;
    unawaited(_beat());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => unawaited(_beat()));
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
    _started = false;
  }

  static Future<void> _beat() async {
    try {
      await TestServerApi.presence(_platform);
    } catch (_) {
      // 心跳失败不打扰用户，下一次继续
    }
  }
}
