import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 系统通知。
///
/// 走 Android 原生通道（MainActivity 里的 bbsgo/notification），
/// 不引第三方插件 —— 只为「请求权限 + 弹一条通知」，没必要背 desugaring 的构建风险。
///
/// 平台不支持时（比如跑单元测试、将来上 iOS 还没写）所有方法都返回 false，
/// 不抛异常，调用方按「没通知」处理即可。
class NotificationService {
  NotificationService._();

  static const MethodChannel _channel = MethodChannel('bbsgo/notification');

  /// 上次查到的权限状态，给设置页之类的地方直接读，不用每次都过桥
  static bool _enabled = false;
  static bool get enabled => _enabled;

  /// 当前有没有通知权限（不会弹窗）
  static Future<bool> status() async {
    try {
      final ok = await _channel.invokeMethod<bool>('status') ?? false;
      _enabled = ok;
      return ok;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('查通知权限失败：${e.message}');
      return false;
    }
  }

  /// 请求权限。13 以下直接返回 true；13+ 会弹系统对话框。
  static Future<bool> request() async {
    try {
      final ok = await _channel.invokeMethod<bool>('request') ?? false;
      _enabled = ok;
      return ok;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('请求通知权限失败：${e.message}');
      return false;
    }
  }

  /// 跳到系统里的本应用通知设置（权限被拒之后的补救入口）
  static Future<void> openSettings() async {
    // Windows 端没有 bbsgo/notification 原生实现，调用会抛
    // MissingPluginException，这里直接返回，避免点了没反应还报错。
    if (Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('settings');
    } on MissingPluginException {
      return;
    } on PlatformException catch (e) {
      debugPrint('打开通知设置失败：${e.message}');
    }
  }

  /// 弹一条通知。没权限时原生侧直接忽略，这里返回 false。
  static Future<bool> show({
    required int id,
    required String title,
    required String body,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('show', {
            'id': id,
            'title': title,
            'body': body,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('发通知失败：${e.message}');
      return false;
    }
  }
}
