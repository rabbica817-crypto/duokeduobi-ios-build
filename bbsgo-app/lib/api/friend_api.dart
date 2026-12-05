import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/friend.dart';
import '../models/json.dart';
import 'api_exception.dart';
import 'client.dart';
import 'config.dart';

/// 好友 / IM 接口（`/friend-api/*`，走 serviceBase）。
///
/// 和商城 / 活动 / 众测 / 下载中心同一套信封与鉴权：
/// token 放 `X-User-Token`，服务端拿它去问 bbs-go 的 `/api/user/current`。
class FriendApi {
  static final ApiClient _client = ApiClient(ApiConfig.serviceBase);

  /// 测试包的隔离区（/ts-api → 3099）暂时不接入好友 / 世界频道：
  /// 统一加 formal 直接走正式服 /friend-api，和正式版共用一份数据。
  static Future<dynamic> _get(String path, {Map<String, dynamic>? query}) =>
      _client.get(path, query: query, formal: true);

  static Future<dynamic> _post(String path, Map<String, dynamic> body) =>
      _client.postJson(path, body, formal: true);

  /// 整体快照：好友、待处理申请、会话列表、未读数。
  static Future<FriendBootstrap> bootstrap() async {
    final data = await _get('/friend-api/bootstrap');
    if (data is! Map<String, dynamic>) return FriendBootstrap.empty;
    return FriendBootstrap.fromJson(data);
  }

  /// 发好友申请。
  /// 发好友申请。
  ///
  /// 带上对方昵称：服务端的好友快照只在自己访问时登记，对方可能
  /// 从没进过好友页，导致申请列表里只显示一串 idEncode（像 3bOOH5x2WKg），
  /// 看起来就是乱码。这里顺手把昵称和头像带过去，服务端会存进快照。
  static Future<void> sendRequest(
    String userId, {
    String message = '',
    String nickname = '',
    String avatar = '',
  }) async {
    await _post('/friend-api/request', {
      'userId': userId,
      if (message.isNotEmpty) 'message': message,
      if (nickname.isNotEmpty) 'nickname': nickname,
      if (avatar.isNotEmpty) 'avatar': avatar,
    });
  }

  /// 处理申请（接受 / 拒绝）。
  static Future<void> handleRequest(String id, {required bool accept}) async {
    await _post('/friend-api/request/handle', {
      'id': id,
      'accept': accept,
    });
  }

  /// 删除好友。
  static Future<void> removeFriend(String userId) async {
    await _post('/friend-api/remove', {'userId': userId});
  }

  /// 拉黑 / 解除拉黑。
  static Future<void> block(String userId, {bool undo = false}) async {
    await _post('/friend-api/block', {
      'userId': userId,
      'undo': undo,
    });
  }

  /// 会话消息列表。[before] 传上一页最早的时间戳做翻页。
  static Future<({FriendThread? thread, List<FriendMessage> messages})>
      messages(String threadId, {int limit = 50, int before = 0}) async {
    final data = await _get('/friend-api/messages', query: {
      'threadId': threadId,
      'limit': limit,
      if (before > 0) 'before': before,
    });
    if (data is! Map<String, dynamic>) {
      return (thread: null, messages: const <FriendMessage>[]);
    }
    final rawThread = data['thread'];
    return (
      thread: rawThread is Map<String, dynamic>
          ? FriendThread.fromJson(rawThread)
          : null,
      messages: jList(data['messages'])
          .whereType<Map<String, dynamic>>()
          .map(FriendMessage.fromJson)
          .toList(),
    );
  }

  /// 发私信。
  static Future<FriendMessage?> send(String to, String text) async {
    final data = await _post('/friend-api/send', {
      'to': to,
      'text': text,
    });
    if (data is Map<String, dynamic>) return FriendMessage.fromJson(data);
    return null;
  }

  /// 标记会话已读。
  static Future<void> markRead(String threadId) async {
    await _post('/friend-api/read', {'threadId': threadId});
  }

  /// 搜索用户（只能搜到已经有过资料快照的人）。
  static Future<List<FriendProfile>> search(String keyword) async {
    final data = await _get('/friend-api/search', query: {'q': keyword});
    if (data is! Map<String, dynamic>) return const [];
    return jList(data['users'])
        .whereType<Map<String, dynamic>>()
        .map(FriendProfile.fromJson)
        .toList();
  }

  /// 长轮询等新消息。服务端最多等 25 秒；有新消息立即返回 true。
  ///
  /// 传 [threadId] = 只监听这一个会话（聊天页用）。
  /// 不传 = 监听「我名下任何变化」（好友列表、未读红点用）——
  /// 列表页不知道该盯哪个会话，只能让服务端盯着这个人。
  ///
  /// 这里用短超时（30 秒）包住服务端的 25 秒，避免客户端先超时。
  static Future<bool> poll(String? threadId, {int ms = 25000}) async {
    try {
      final data = await _get('/friend-api/poll', query: {
        if (threadId != null && threadId.isNotEmpty) 'threadId': threadId,
        'ms': ms,
      });
      if (data is Map<String, dynamic>) return jBool(data['changed']);
      return false;
    } on ApiException {
      // 网络抖动 / 服务端 502 都当作「这一轮没消息」，让调用方继续下一轮
      return false;
    } catch (_) {
      return false;
    }
  }
  /// 世界频道消息（按时间升序，[limit] 最多 200）。
  static Future<List<WorldMessage>> worldMessages({int limit = 100}) async {
    final data = await _get('/friend-api/world/messages', query: {
      'limit': limit,
    });
    if (data is! Map<String, dynamic>) return const [];
    return jList(data['messages'])
        .whereType<Map<String, dynamic>>()
        .map(WorldMessage.fromJson)
        .toList();
  }

  /// 世界频道发言。
  static Future<WorldMessage?> worldSend(String text) async {
    final data = await _post('/friend-api/world/send', {
      'text': text,
    });
    if (data is Map<String, dynamic>) return WorldMessage.fromJson(data);
    return null;
  }

  /// 世界频道长轮询。[after] 传最后一条消息 id；有新消息返回 true。
  static Future<bool> worldPoll(String after, {int ms = 25000}) async {
    try {
      final data = await _get('/friend-api/world/poll', query: {
        'after': after,
        'ms': ms,
      });
      if (data is Map<String, dynamic>) return jBool(data['changed']);
      return false;
    } on ApiException {
      return false;
    } catch (_) {
      return false;
    }
  }
}

/// 好友功能的远程开关。
///
/// 需求是「代码预埋、不显示入口，后续用补丁远程下发开启」。做法：
///   1. 3.1.0 整包带上全部好友代码，但入口默认不渲染；
///   2. 开关值存在本地（SharedPreferences），并可从服务端覆盖；
///   3. 后续补丁只改「读取开关的逻辑」，不需要再改原生代码。
///
/// 优先级：服务端下发的值 > 本地手工设置 > 默认值（关闭）。
class FriendFeature {
  FriendFeature._();

  static const String _kLocal = 'friend_feature_enabled';
  static const String _kRemote = 'friend_feature_remote';

  /// 编译期兜底。
  ///
  /// 3.1.0 时这里是 false（好友系统还没上线，不想让用户看到入口）。
  /// 3.1.2 起好友系统正式开放，默认改成 true：
  ///   - 没联过网、没拿到服务端配置的新装用户，也能直接看到入口；
  ///   - 服务端 appEnabled=false 时仍会被 syncFromServer() 覆盖成 false。
  ///
  /// 为什么之前 App 里「就是没有好友入口」：
  ///   这里 false + 本地从未写过 true + syncFromServer 从没被调用，
  ///   三个条件叠加，入口永远是关的。服务端把 appEnabled 改成 true 也没用，
  ///   因为 App 压根没去读它。
  static const bool compileDefault = true;

  /// 开关变化通知。界面用它重建，避免读到旧值。
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(
    compileDefault,
  );

  static bool get isEnabled => enabled.value;

  static bool _loaded = false;
  static bool get loaded => _loaded;

  /// 缓存格式版本。
  ///
  /// 老版本（3.1.0 / 3.1.1）在启动时、用户还没登录的情况下就调了
  /// syncFromServer()，服务端回的是「未登录」分支的 enabled，
  /// 于是把 remote=false 写进了 SharedPreferences。
  ///
  /// 这条缓存优先级高于 compileDefault，所以哪怕 3.1.2 把默认值改成 true，
  /// 老用户升级后入口**仍然是关的**——除非清数据重装。
  ///
  /// 加这个版本号就是为了对付这种情况：读到旧版本缓存时整条丢掉，
  /// 让新的默认值生效。以后再改默认值，把 _kCacheVer 加一即可。
  static const int _kCacheVer = 2;
  static const String _kVerKey = 'friend_feature_cache_ver';

  /// 从本地读开关。启动时调用一次即可。
  static Future<void> load() async {
    bool next = compileDefault;
    try {
      final prefs = await SharedPreferences.getInstance();

      // 旧版本留下的缓存直接作废，否则入口永远打不开
      final ver = prefs.getInt(_kVerKey) ?? 1;
      if (ver < _kCacheVer) {
        await prefs.remove(_kRemote);
        await prefs.remove(_kLocal);
        await prefs.setInt(_kVerKey, _kCacheVer);
        next = compileDefault;
      } else {
        final remote = prefs.getBool(_kRemote);
        final local = prefs.getBool(_kLocal);
        next = remote ?? local ?? compileDefault;
      }
    } catch (_) {
      next = compileDefault;
    }
    _loaded = true;
    if (enabled.value != next) enabled.value = next;
  }

  /// 服务端下发的开关。
  /// 传 null 表示清除远端覆盖，回落到本地值。
  static Future<void> setRemote(bool? value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // 写远端值时顺手把版本号补上，避免下次启动又被当成旧缓存清掉
      await prefs.setInt(_kVerKey, _kCacheVer);
      if (value == null) {
        await prefs.remove(_kRemote);
      } else {
        await prefs.setBool(_kRemote, value);
      }
    } catch (_) {
      // 存不进去也不影响本次会话
    }
    await load();
  }

  /// 本地手工开关（调试用）。
  static Future<void> setLocal(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kLocal, value);
    } catch (_) {}
    await load();
  }

  /// 向服务端问一次开关状态并缓存。
  ///
  /// 读的是 **appEnabled**（App 入口开关），不是 enabled（功能总开关）。
  /// 两者含义不同：
  ///   enabled    = 好友功能整体开不开，网页和 App 都受影响
  ///   appEnabled = 只控制 App 里显不显示入口，网页不受影响
  /// 以前这里读的是 enabled，管理员在后台只关 App 入口时，App 侧毫无反应。
  ///
  /// 服务端没开就明确回 false，把远端值写成 false —— 这样即使编译期默认值是
  /// true 也能被关掉。网络失败**不动**本地缓存，避免一次断网就把入口藏了。
  static Future<void> syncFromServer() async {
    try {
      final data = await FriendApi._get('/friend-api/bootstrap');
      if (data is! Map<String, dynamic>) return;

      // App 入口以 appEnabled 为准；老服务端没有这个字段时退回 enabled。
      final app = data['appEnabled'];
      final all = data['enabled'];
      final flag = app is bool ? app : (all is bool ? all : null);
      if (flag == null) return;

      await setRemote(flag);
    } catch (_) {
      // 网络问题：保持现有状态，不要因为一次请求失败就改开关
    }
  }
}
