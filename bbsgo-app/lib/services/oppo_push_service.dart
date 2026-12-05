import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/endpoints.dart';
import '../state/session.dart';

/// OPPO 推送注册。
///
/// ────────────────────────────────────────────────────────────
/// 这条链路和「本地通知」的区别
/// ────────────────────────────────────────────────────────────
/// 之前的 NoticeWatcher 是**本地轮询**：App 开着才会去拉通知，
/// 划掉就收不到。
///
/// OPPO Push 是**系统级推送**：即使 App 没开，只要设备在线，
/// OPPO 的推送服务会把消息投递到通知栏。
///
/// 两者的关系：推送到达 → 用户点开 → App 启动 → 拉到完整内容。
/// 所以推送只负责「提醒」，内容还是从接口拿。
///
/// ────────────────────────────────────────────────────────────
/// 为什么 regId 必须上报服务端
/// ────────────────────────────────────────────────────────────
/// 发推送的是服务端，不是 App。服务端要知道「发给哪台设备」，
/// 就必须持有这台设备的 regId。App 本地拿到 regId 没有任何用处。
///
/// ────────────────────────────────────────────────────────────
/// 设备兼容性
/// ────────────────────────────────────────────────────────────
/// OPPO Push 只在一部分设备上可用：
///   - OPPO / 一加 / realme 手机（内置 OPPO 推送服务）
///   - 其它品牌（小米、华为、vivo）需要各自厂商的通道
///
/// 所以这里所有失败都要静默降级——拿不到 regId 就用本地轮询，
/// 不能因为推送不可用让 App 出问题。
class OppoPushService {
  OppoPushService._();

  static const MethodChannel _channel = MethodChannel('bbsgo/push');

  static const String _lastUploadedKey = 'oppo.push.uploadedRegId';

  /// 上次上报成功的 regId，避免重复上报。
  static String? _uploaded;

  /// 本机当前的 regId（内存缓存）。
  static String? currentRegId;

  /// 是否支持 OPPO 推送。非 OPPO 系设备返回 false。
  static Future<bool> supported() async {
    if (!Platform.isAndroid) return false;
    try {
      final v = await _channel.invokeMethod<bool>('supported');
      return v ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 启动：注册并把 regId 上报服务端。
  ///
  /// 幂等，重复调用安全。失败静默——推送不可用不影响 App 其它功能。
  static Future<void> start() async {
    if (!Platform.isAndroid) return;
    if (!Session.instance.isLoggedIn) return;

    try {
      // 1. 让原生侧开始注册
      await _channel.invokeMethod<bool>('start');

      // 2. 拿 regId。可能是缓存，也可能要等注册回调。
      //    原生侧会在没拿到时挂起 result，最多等到注册完成。
      final regId = await _channel.invokeMethod<String>('getRegId');
      if (regId == null || regId.isEmpty) return;

      currentRegId = regId;

      // 3. 上报服务端。同一个 regId 只报一次。
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getString(_lastUploadedKey);
      if (last == regId && _uploaded == regId) return;

      final ok = await _upload(regId);
      if (ok) {
        _uploaded = regId;
        await prefs.setString(_lastUploadedKey, regId);
      }
    } catch (e) {
      // 设备不支持、没有 OPPO 推送服务、网络失败——都不该打扰用户
      debugPrint('OPPO Push 启动失败：$e');
    }
  }

  /// 强制重新注册并上报（用户手动点「重新注册」时用）。
  static Future<bool> reRegister() async {
    if (!Platform.isAndroid) return false;
    try {
      await _channel.invokeMethod<bool>('register');
      await Future<void>.delayed(const Duration(seconds: 2));
      final regId = await _channel.invokeMethod<String>('getRegId');
      if (regId == null || regId.isEmpty) return false;
      currentRegId = regId;
      final ok = await _upload(regId);
      if (ok) {
        final prefs = await SharedPreferences.getInstance();
        _uploaded = regId;
        await prefs.setString(_lastUploadedKey, regId);
      }
      return ok;
    } catch (e) {
      debugPrint('OPPO Push 重新注册失败：$e');
      return false;
    }
  }

  static Future<bool> _upload(String regId) async {
    try {
      await ShopApi.savePushToken(regId: regId, platform: 'oppo');
      return true;
    } catch (e) {
      debugPrint('上报推送 regId 失败：$e');
      return false;
    }
  }
}
