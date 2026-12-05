import 'dart:io';

import 'package:flutter/services.dart';

/// 用外部浏览器打开一个 URL。
///
/// 为什么要三级降级：3.0.0 基线包里**没有** url_launcher，也没有任何
/// 「打开浏览器」的原生通道；而 Shorebird 补丁只能改 Dart 代码，加不了插件、
/// 改不了 AndroidManifest。所以补丁里只能走系统 `am` 命令（纯 Dart，
/// 零依赖）。3.0.1 整包会补上 `bbsgo/browser` 原生通道，届时同一份
/// Dart 代码会优先走正经的 ACTION_VIEW，不用再发一次补丁。
///
/// 顺序：原生通道（3.0.1+） → Windows `cmd start` / Android am 命令 → 复制链接（兜底）。
/// 返回 true = 已拉起浏览器；false = 只做到了复制链接，需要用户手动粘贴。
class BrowserLauncher {
  BrowserLauncher._();

  static const MethodChannel _channel = MethodChannel('bbsgo/browser');

  static Future<bool> open(String url) async {
    // ---- 1. 原生通道（正式做法，3.0.1 整包起才有）----
    try {
      final ok = await _channel.invokeMethod<bool>('open', {'url': url});
      if (ok == true) return true;
    } on MissingPluginException {
      // 3.0.0 基线没注册这个通道，正常降级
    } on PlatformException {
      // 原生侧 startActivity 抛了（例如没有任何能处理该 URL 的浏览器）
    } catch (_) {
      // 通道返回了非预期类型，也继续降级
    }

    // ---- 2. Windows：用 cmd start 拉起系统默认浏览器 ----
    // 桌面端没有 bbsgo/browser 通道，start 是唯一的纯 Dart 办法。
    // 第三个参数传空串，占住 start 的「窗口标题」位，避免 URL 被当成标题。
    if (Platform.isWindows) {
      try {
        final result = await Process.run(
          'cmd',
          ['/c', 'start', '', url],
        ).timeout(const Duration(seconds: 6));
        if (result.exitCode == 0) return true;
      } catch (_) {
        // 没有关联浏览器 / cmd 被策略拦了，走兜底复制
      }
    }

    // ---- 3. 系统 am 命令（补丁里唯一不改原生代码的办法）----
    if (Platform.isAndroid) {
      try {
        // am 是 shell 脚本，必须用 sh -c 起；URL 用单引号包住并转义内部单引号。
        // URL 由 ApiConfig.serviceBase + 服务端发的 UUID 票据组成，不含用户输入。
        final safe = url.replaceAll("'", r"'\''");
        final result = await Process.run(
          '/system/bin/sh',
          [
            '-c',
            "am start -a android.intent.action.VIEW -d '$safe' -f 0x10000000",
          ],
        ).timeout(const Duration(seconds: 6));
        final err = '${result.stderr}'.trim();
        if (result.exitCode == 0 &&
            !err.contains('Error') &&
            !'${result.stdout}'.contains('Error')) {
          return true;
        }
      } catch (_) {
        // 个别 ROM 会拦 app 进程执行 am，走兜底
      }
    }

    // ---- 4. 兜底：把链接放进剪贴板，用户粘到浏览器即可 ----
    await copy(url);
    return false;
  }

  /// 只复制链接，不尝试跳转。页面上始终保留这个入口。
  static Future<void> copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
  }
}
