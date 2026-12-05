import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// token 持久化。内存里保存一份供请求头使用，同时落盘。
///
/// Windows 单文件版由启动器设置 `XINHUO_ROOT`（一个确认可写的目录）。
/// 某些机器上 `%APPDATA%` 写入会被安全策略拒绝，SharedPreferences 会
/// 静默失败，表现就是每次重启都要重新登录。所以 Windows 下优先把
/// token 写到启动器的数据目录，和补丁、程序文件放在一起。
class TokenStore {
  const TokenStore._();

  static const String _key = 'bbsgo.mobile.token';

  static String? token;

  /// Windows 单文件版的 token 文件；其它情况返回 null，走 SharedPreferences。
  static String? get _winTokenFile {
    if (!Platform.isWindows) return null;
    final root = Platform.environment['XINHUO_ROOT'];
    if (root == null || root.isEmpty) return null;
    return '$root\\session\\token.txt';
  }

  static Future<void> load() async {
    final path = _winTokenFile;
    if (path != null) {
      try {
        final file = File(path);
        final saved = file.existsSync() ? file.readAsStringSync().trim() : '';
        token = saved.isEmpty ? null : saved;
      } catch (_) {
        token = null;
      }
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      token = (saved == null || saved.isEmpty) ? null : saved;
    } catch (_) {
      token = null;
    }
  }

  static Future<void> save(String value) async {
    token = value;
    final path = _winTokenFile;
    if (path != null) {
      try {
        final file = File(path);
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(value);
      } catch (_) {
        // 持久化失败不影响本次会话
      }
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, value);
    } catch (_) {
      // 持久化失败不影响本次会话
    }
  }

  static Future<void> clear() async {
    token = null;
    final path = _winTokenFile;
    if (path != null) {
      try {
        final file = File(path);
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {
      // ignore
    }
  }

  static bool get hasToken => token != null && token!.isNotEmpty;
}
