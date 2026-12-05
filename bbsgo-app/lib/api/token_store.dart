import 'package:shared_preferences/shared_preferences.dart';

/// token 持久化。内存里保存一份供请求头使用，同时落到 SharedPreferences。
class TokenStore {
  const TokenStore._();

  static const String _key = 'bbsgo.mobile.token';

  static String? token;

  static Future<void> load() async {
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
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, value);
    } catch (_) {
      // 持久化失败不影响本次会话
    }
  }

  static Future<void> clear() async {
    token = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {
      // ignore
    }
  }

  static bool get hasToken => token != null && token!.isNotEmpty;
}
