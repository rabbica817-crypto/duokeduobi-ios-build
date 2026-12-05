import 'package:flutter/foundation.dart';

import '../api/endpoints.dart';
import '../widgets/user_badge.dart';

/// 身份牌缓存。
///
/// 为什么需要缓存：帖子列表、评论、好友列表都要显示身份牌，
/// 如果每个组件都自己请求一次 `/shop-api/badges/of`，一个列表页
/// 就会打出几十个请求。
///
/// 策略：
///   - 按 userId 缓存，命中就不再请求
///   - 批量拉取：一次问最多 100 个，服务端支持
///   - 60 秒后过期，允许站长改牌后自然刷新
///   - 拉取失败不抛错（身份牌是锦上添花，不能因为它让页面崩）
///
/// 用法：
///   BadgeCache.instance.ensure(['u1', 'u2']);
///   final badge = BadgeCache.instance.get('u1');
class BadgeCache {
  BadgeCache._();
  static final BadgeCache instance = BadgeCache._();

  /// userId -> 佩戴的牌。null 表示「查过了，没有牌」。
  final Map<String, UserBadge?> _cache = {};

  /// userId -> 上次查询时间
  final Map<String, int> _at = {};

  /// 正在请求中的 userId，避免重复请求
  final Set<String> _pending = {};

  static const int _ttlMs = 60 * 1000;

  /// 通知界面刷新（拿到新数据后调用）。
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// 取某个用户佩戴的牌。没查过或过期就返回 null 并触发后台拉取。
  UserBadge? get(String userId) {
    final key = userId.trim();
    if (key.isEmpty) return null;

    final at = _at[key];
    final expired = at == null || DateTime.now().millisecondsSinceEpoch - at > _ttlMs;
    if (expired && !_pending.contains(key)) {
      // 后台拉，不阻塞调用方——这一帧先显示没有牌，拉到后 notify 刷新
      ensure([key]);
    }
    return _cache[key];
  }

  /// 批量确保已缓存。已经在缓存里且没过期的不再请求。
  Future<void> ensure(List<String> userIds) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final need = <String>[];
    for (final raw in userIds) {
      final id = raw.trim();
      if (id.isEmpty) continue;
      if (_pending.contains(id)) continue;
      final at = _at[id];
      if (at != null && now - at <= _ttlMs) continue;
      if (!need.contains(id)) need.add(id);
    }
    if (need.isEmpty) return;

    // 服务端一次最多 100 个
    final batch = need.take(100).toList();
    for (final id in batch) {
      _pending.add(id);
    }

    try {
      final map = await ShopApi.badgesOf(batch);
      for (final id in batch) {
        // 服务端只返回「有佩戴牌」的人，没返回就是没有
        _cache[id] = map[id];
        _at[id] = DateTime.now().millisecondsSinceEpoch;
      }
      revision.value += 1;
    } catch (_) {
      // 网络失败：不写 _at，下次还会重试；也不抛错
      // 但要清掉 pending，否则永远不会重试
    } finally {
      for (final id in batch) {
        _pending.remove(id);
      }
    }
  }

  /// 清空缓存（佩戴状态变了以后调用，强制重拉）。
  void invalidate([String? userId]) {
    if (userId == null) {
      _cache.clear();
      _at.clear();
    } else {
      _cache.remove(userId);
      _at.remove(userId);
    }
    revision.value += 1;
  }
}
