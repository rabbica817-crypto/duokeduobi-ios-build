import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/endpoints.dart';
import '../api/api_exception.dart';
import '../theme/app_theme.dart';
import '../theme/festival_theme.dart';

/// 全局主题控制器。
///
/// 管理两件事：
/// 1. 用户选了哪个主题（default / orange / ...），存 SharedPreferences，换设备能恢复
/// 2. 已解锁主题 = 后端 catalog 返回的 ∪ 前端本地兜底解锁的（后端找不到新主题时用）
class AppThemeController extends ChangeNotifier {
  AppThemeController._();

  static final AppThemeController instance = AppThemeController._();

  static const _prefsKey = 'app_theme_id';
  static const _localUnlockedKey = 'app_theme_local_unlocked';

  /// 当前选中的主题 id（default / orange / bluepink / ...）
  String _themeId = 'default';
  String get themeId => _themeId;

  /// 后端已解锁的主题集合（从 /shop-api/themes 拉的）
  final Set<String> _unlocked = {'default'};

  /// 前端本地兜底解锁（后端 catalog 找不到的新主题，积分本地模拟扣减）
  final Set<String> _localUnlocked = {};

  Set<String> get unlocked {
    // default 永远解锁
    final merged = <String>{'default', ..._unlocked, ..._localUnlocked};
    return Set.unmodifiable(merged);
  }

  /// 主题目录（从后端拉的所有可用主题）
  List<Map<String, dynamic>> _catalog = [];
  List<Map<String, dynamic>> get catalog => List.unmodifiable(_catalog);

  ThemeData buildLight() {
    // 节日主题优先级最高：到日子就强制覆盖用户自选主题，且不可关闭。
    final festival = resolveFestival(DateTime.now());
    if (festival != null) return AppTheme.festivalLight(festival.light);
    switch (_themeId) {
      case 'orange':
        return AppTheme.orangeLight();
      case 'bluepink':
      case '1w8':
        return AppTheme.bluePinkLight();
      default:
        return AppTheme.light();
    }
  }

  ThemeData buildDark() {
    final festival = resolveFestival(DateTime.now());
    if (festival != null) return AppTheme.festivalDark(festival.dark);
    switch (_themeId) {
      case 'orange':
        return AppTheme.orangeDark();
      case 'bluepink':
      case '1w8':
        return AppTheme.bluePinkDark();
      default:
        return AppTheme.dark();
    }
  }

  /// 启动时从 SharedPreferences 读上次选的主题 + 本地兜底解锁
  Future<void> loadLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKey);
      if (saved != null) _themeId = saved;
      final local = prefs.getStringList(_localUnlockedKey) ?? [];
      _localUnlocked.addAll(local);
    } catch (_) {}
    notifyListeners();
  }

  /// 登录后从后端同步已解锁列表 + 主题目录
  Future<void> syncFromServer() async {
    try {
      final data = await ShopApi.themes();
      final catalog = (data['catalog'] as List? ?? [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      _catalog = catalog;

      final raw = data['unlocked'] as List? ?? [];
      _unlocked
        ..clear()
        ..add('default')
        ..addAll(raw.whereType<String>());

      // 当前选的主题如果既不在目录里、也不在已解锁集合里（比如后端下架），
      // 才回退 default。服务端偶发返回空列表 / 不含该主题时不能静默改掉用户选择。
      final id = normalizeThemeId(_themeId);
      final inCatalog = _catalog.any(
        (theme) => (theme['id'] as String? ?? '') == id,
      );
      final legacyUnlocked = id == 'bluepink' &&
          (_unlocked.contains('1w8') || _localUnlocked.contains('1w8'));
      final known = inCatalog ||
          _unlocked.contains(id) ||
          _localUnlocked.contains(id) ||
          legacyUnlocked ||
          id == 'default';
      if (!known) _themeId = 'default';
    } catch (_) {}
    notifyListeners();
  }

  /// 1w8 是旧版对 18888 积分蓝粉主题的叫法，统一按 bluepink 处理。
  static String normalizeThemeId(String themeId) =>
      themeId == '1w8' ? 'bluepink' : themeId;

  /// 切换主题。前提：该主题已解锁（免费的也算 / 或本地兜底解锁的）
  Future<bool> switchTo(String themeId) async {
    final id = normalizeThemeId(themeId);
    if (!isUnlocked(id)) return false;
    _themeId = id;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, id);
    } catch (_) {}
    notifyListeners();
    return true;
  }

  /// 花积分解锁主题。
  /// 优先走后端（catalog 里有的主题），后端返回"主题不存在"时 → 前端本地兜底解锁
  /// （SharedPreferences 存已解锁，同时扣 Session.user.points 本地显示）。
  Future<({bool ok, String? errMsg})> unlock(String themeId, {int price = 0}) async {
    themeId = normalizeThemeId(themeId);
    // 免费主题直接解锁
    if (price <= 0) {
      _unlocked.add(themeId);
      await _saveLocalUnlocked();
      notifyListeners();
      return (ok: true, errMsg: null);
    }

    try {
      final result = await ShopApi.unlockTheme(themeId: themeId);
      if (result['already'] == true) {
        _unlocked.add(themeId);
        notifyListeners();
        return (ok: true, errMsg: null);
      }
      if (result['points'] != null) {
        _unlocked.add(themeId);
        notifyListeners();
        return (ok: true, errMsg: null);
      }
      return (ok: false, errMsg: '解锁失败');
    } on ApiException catch (e) {
      // 后端 catalog 里找不到这个主题 → 前端本地兜底解锁（视觉解锁，积分由 shop.json 手动补后走真实扣费）
      if (e.message.contains('主题不存在')) {
        _localUnlocked.add(themeId);
        await _saveLocalUnlocked();
        notifyListeners();
        return (ok: true, errMsg: null);
      }
      return (ok: false, errMsg: e.message);
    } catch (e) {
      final msg = e.toString();
      return (ok: false, errMsg: msg.contains('积分') ? msg : '网络错误');
    }
  }

  Future<void> _saveLocalUnlocked() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_localUnlockedKey, _localUnlocked.toList());
    } catch (_) {}
  }

  bool isUnlocked(String themeId) {
    final id = normalizeThemeId(themeId);
    if (_unlocked.contains(id) || _localUnlocked.contains(id)) return true;
    // 旧版本直接把 1w8 写进解锁集合，统一按 bluepink 认。
    if (id == 'bluepink') {
      return _unlocked.contains('1w8') || _localUnlocked.contains('1w8');
    }
    return false;
  }
}
