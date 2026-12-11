import 'dart:convert';

import '../models/activity.dart';
import '../models/beta.dart';
import '../models/category.dart';
import '../models/checkin.dart';
import '../models/comment.dart';
import '../models/download.dart';
import '../models/headline.dart';
import '../models/json.dart';
import '../models/notice.dart';
import '../models/reward.dart';
import '../models/shop.dart';
import '../models/topic.dart';
import '../models/user.dart';
import '../widgets/user_badge.dart';
import 'api_exception.dart';
import 'client.dart';
import 'config.dart';

class Captcha {
  const Captcha({required this.id, required this.base64});

  final String id;

  /// 纯 base64（不含 data:image/png;base64, 前缀）
  final String base64;

  List<int> get bytes {
    var raw = base64;
    final comma = raw.indexOf(',');
    if (raw.startsWith('data:') && comma >= 0) {
      raw = raw.substring(comma + 1);
    }
    return base64Decode(raw.replaceAll(RegExp(r'\s'), ''));
  }
}

/// 论坛接口（bbs-go，/api/*）。
class ForumApi {
  ForumApi._();

  static final ApiClient _client = ApiClient(ApiConfig.forumBase);

  static Future<List<Category>> categories() async {
    final data = await _client.get('/api/topic/categories');
    return jList(data)
        .whereType<Map<String, dynamic>>()
        .map(Category.fromJson)
        .toList();
  }

  static Future<PageResult<Topic>> topics({
    String? categoryId,
    String? cursor,
  }) async {
    final data = await _client.get(
      '/api/topic/topics',
      query: {'categoryId': categoryId, 'cursor': cursor},
    );
    return PageResult.fromJson<Topic>(data, Topic.fromJson);
  }

  /// 某个用户发布的帖子。bbs-go 的 GET /api/topic/user_topics。
  ///
  /// 首页 / 个人页都用这个接口；[userId] 传 bbs-go 的加密 id（User.id）。
  static Future<PageResult<Topic>> userTopics({
    required String userId,
    String? cursor,
  }) async {
    final data = await _client.get(
      '/api/topic/user_topics',
      query: {'userId': userId, 'cursor': cursor},
    );
    return PageResult.fromJson<Topic>(data, Topic.fromJson);
  }

  static Future<Topic> topic(String id) async {
    final data = await _client.get('/api/topic/${Uri.encodeComponent(id)}');
    if (data is! Map<String, dynamic>) {
      throw ApiException('帖子不存在或已被删除');
    }
    return Topic.fromJson(data);
  }

  static Future<PageResult<Comment>> comments(
    String topicId, {
    String? cursor,
  }) async {
    final data = await _client.get(
      '/api/comment/comments',
      query: {
        'entityType': 'topic',
        'entityId': topicId,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return PageResult.fromJson<Comment>(data, Comment.fromJson);
  }

  /// 发表评论。bbs-go 的 POST /api/comment/create。
  ///
  /// 字段对应 [req.CreateCommentReq]：`entityType` / `entityId` / `content` /
  /// `imageList` / `quoteId`。entityId 传的是 idcodec 编码后的字符串（帖子 id 原样）。
  ///
  /// ⚠️ `imageList` 服务端用 `gjson.Parse` 解析，必须是 **JSON 数组字符串**
  /// （`[{"url":"..."}]`），逗号分隔会被静默忽略。
  /// 成功时返回服务端渲染好的评论对象。
  static Future<Comment?> createComment({
    required String topicId,
    required String content,
    int quoteId = 0,
    List<String> imageList = const [],
  }) async {
    final data = await _client.postJson('/api/comment/create', {
      'entityType': 'topic',
      'entityId': topicId,
      'content': content,
      if (quoteId > 0) 'quoteId': quoteId,
      if (imageList.isNotEmpty)
        'imageList': jsonEncode([
          for (final url in imageList) {'url': url},
        ]),
    });
    if (data is Map<String, dynamic>) return Comment.fromJson(data);
    return null;
  }

  /// 删除自己的评论（或管理员删任意）。bbs-go POST /api/comment/delete/{id}。
  static Future<void> deleteComment(int commentId) async {
    await _client.postJson('/api/comment/delete/$commentId', {});
  }

  /// 修改头像。bbs-go POST /api/user/update_avatar，form 参数 avatar 是上传后的相对 URL。
  /// 流程：ForumApi.uploadImage(path) 拿到 url → 传给 updateAvatar。
  static Future<void> updateAvatar(String avatarUrl) async {
    await _client.postForm('/api/user/update_avatar', {
      'avatar': avatarUrl,
    });
  }

  /// 上传一张图片，返回可访问的相对 URL（形如 `/res/uploads/xxx.jpg`）。
  ///
  /// bbs-go 的 UploadHandle 固定读表单字段 `image`，换名字会拿不到文件；
  /// 返回体是 `{url: "/res/uploads/..."}`，展示时用 [ApiConfig.media] 拼域名。
  static Future<String?> uploadImage(String filePath) async {
    final data = await _client.uploadFile('/api/upload', 'image', filePath);
    if (data is! Map<String, dynamic>) return null;
    final url = data['url'] ?? data['path'] ?? data['preview'];
    if (url == null) return null;
    final text = url.toString().trim();
    return text.isEmpty ? null : text;
  }

  static Future<Captcha> captcha() async {    final data = await _client.get('/api/captcha/request');
    if (data is! Map<String, dynamic>) {
      throw ApiException('获取验证码失败，请稍后重试');
    }
    final id = jString(data['captchaId']);
    final image = jString(data['captchaBase64']);
    if (id.isEmpty || image.isEmpty) {
      throw ApiException('获取验证码失败，请稍后重试');
    }
    return Captcha(id: id, base64: image);
  }

  static Future<LoginResult> signIn({
    required String username,
    required String password,
    required String captchaId,
    required String captchaCode,
  }) async {
    final data = await _client.postForm('/api/login/signin', {
      'username': username,
      'password': password,
      'captchaId': captchaId,
      'captchaCode': captchaCode,
      'captchaProtocol': 1,
    });
    if (data is! Map<String, dynamic>) {
      throw ApiException('登录失败，请稍后重试');
    }
    final result = LoginResult.fromJson(data);
    if (result.token.isEmpty) {
      throw ApiException('服务端未返回 token，登录未生效');
    }
    return result;
  }

  /// 注册。bbs-go 的 signup 要求 用户名 + 昵称 + 邮箱 + 密码 + 图片验证码。
  ///
  /// 成功后**直接返回 token**，和登录一样，所以注册完不用再登录一次。
  /// 参数名必须和 Web 端 `src/lib/store.tsx` 里完全一致（尤其是 `rePassword`
  /// 和 `captchaProtocol`），少一个 bbs-go 就会报参数校验失败。
  static Future<LoginResult> signUp({
    required String username,
    required String nickname,
    required String email,
    required String password,
    required String rePassword,
    required String captchaId,
    required String captchaCode,
  }) async {
    final data = await _client.postForm('/api/login/signup', {
      'username': username,
      'nickname': nickname,
      'email': email,
      'password': password,
      'rePassword': rePassword,
      'captchaId': captchaId,
      'captchaCode': captchaCode,
      'captchaProtocol': 1,
    });
    if (data is! Map<String, dynamic>) {
      throw ApiException('注册失败，请稍后重试');
    }
    final result = LoginResult.fromJson(data);
    if (result.token.isEmpty) {
      throw ApiException('注册成功但服务端未返回 token，请手动登录');
    }
    return result;
  }

  static Future<User?> currentUser() async {
    final data = await _client.get('/api/user/current');
    if (data is Map<String, dynamic>) return User.fromJson(data);
    return null;
  }

  /// 发帖（创建主题）。bbs-go 的 POST /api/topic/create，JSON body。
  ///
  /// [categoryId] 是分类 id 的字符串形式（App 的 Category.id），内部转成 int64 提交。
  /// 内容按 markdown 提交，服务端用 Lute 渲染成 HTML 存储。
  /// 站点 topicCaptcha=false，无需验证码。
  static Future<String> createTopic({
    required String title,
    required String content,
    required String categoryId,
    List<String> tags = const [],
    List<String> imageList = const [],
    int type = 0,
  }) async {
    final data = await _client.postJson('/api/topic/create', {
      'type': type,
      'categoryId': int.tryParse(categoryId) ?? 0,
      'title': title,
      'content': content,
      'contentType': 'markdown',
      'hideContent': '',
      'tags': tags,
      // 发帖的 imageList 是 []ImageDTO（对象数组），
      // 和评论的 imageList（JSON 字符串）不一样，别混用。
      'imageList': [
        for (final url in imageList) {'url': url},
      ],
      'attachmentIds': const <dynamic>[],
    });
    if (data is Map<String, dynamic>) return jString(data['id']);
    return '';
  }

  /// 编辑帖子。bbs-go 的路由是 POST /api/topic/edit/{id}，body 与发帖一致。
  static Future<void> editTopic({
    required String id,
    required String title,
    required String content,
    required String categoryId,
    List<String> tags = const [],
    List<String> imageList = const [],
  }) async {
    await _client.postJson('/api/topic/edit/${Uri.encodeComponent(id)}', {
      'title': title,
      'content': content,
      'contentType': 'markdown',
      'categoryId': int.tryParse(categoryId) ?? 0,
      'tags': tags,
      'imageList': [
        for (final url in imageList) {'url': url},
      ],
    });
  }

  /// 删除帖子。POST /api/topic/delete/{id}。
  static Future<void> deleteTopic(String id) async {
    await _client.postJson('/api/topic/delete/${Uri.encodeComponent(id)}', {});
  }

  /// 点赞 / 取消点赞。bbs-go 的 /api/like/like、/api/like/unlike（form 参数）。
  ///
  /// 这只是帖子上的总赞数；头条算法用的「谁第一次赞的」由 HeadlineApi 另记一份。
  static Future<void> setTopicLike(String id, bool like) async {
    await _client.postForm(
      like ? '/api/like/like' : '/api/like/unlike',
      {'entityType': 'topic', 'entityId': id},
    );
  }

  /// 置顶 / 取消置顶。POST /api/topic/sticky/{id}?sticky=bool。
  ///
  /// 这两个开关 bbs-go 从 URL 参数读，不走 JSON body：
  /// recommend 会直接报 "unable to find param value"，
  /// sticky 在测试服 /ts-api 转发时 body 会丢，表现为「提示成功但没生效」。
  static Future<void> setTopicSticky(String id, bool sticky) async {
    await _client.postJson(
      '/api/topic/sticky/${Uri.encodeComponent(id)}',
      const {},
      query: {'sticky': sticky},
    );
  }

  /// 推荐 / 取消推荐。POST /api/topic/recommend/{id}?recommend=bool。
  static Future<void> setTopicRecommend(String id, bool recommend) async {
    await _client.postJson(
      '/api/topic/recommend/${Uri.encodeComponent(id)}',
      const {},
      query: {'recommend': recommend},
    );
  }

  /* ---------------- 关注 / 粉丝（bbs-go 原生 fans 接口） ---------------- */

  /// 某人关注了谁。GET /api/fans/followed?userId=<编码 id>。
  ///
  /// bbs-go 返回 `{results: [UserInfo...], cursor, hasMore}`，每页 10 条；
  /// 这里自动翻页，调用方拿到的就是完整列表。
  static Future<List<FollowUser>> followed(String userId) =>
      _followList('/api/fans/followed', userId);

  /// 某人的粉丝。GET /api/fans/fans?userId=<编码 id>。
  static Future<List<FollowUser>> fans(String userId) =>
      _followList('/api/fans/fans', userId);

  /// 关注。POST /api/fans/follow，body {userId}。
  ///
  /// bbs-go 的 handler 用 `FormValue` 读参数（query + 表单），
  /// 所以 query 和 JSON body 都带上，兼容两种读法。
  static Future<void> follow(String userId) async {
    await _client.postJson(
      '/api/fans/follow',
      {'userId': userId},
      query: {'userId': userId},
    );
  }

  /// 取消关注。POST /api/fans/unfollow，body {userId}。
  static Future<void> unfollow(String userId) async {
    await _client.postJson(
      '/api/fans/unfollow',
      {'userId': userId},
      query: {'userId': userId},
    );
  }

  /// 当前用户是否关注了 [userId]。
  ///
  /// bbs-go 有专用的 `GET /api/fans/is_followed?userId=`，直接返回 bool，
  /// 优先用它；老服务端没有这个接口时，[$currentUserId] 不为空则退回
  /// 「拉我关注的人，看目标是否在里面」。
  static Future<bool> isFollowing(
    String userId, {
    String currentUserId = '',
  }) async {
    try {
      final data = await _client.get(
        '/api/fans/is_followed',
        query: {'userId': userId},
      );
      if (data is bool) return data;
      final map = jMap(data);
      if (map.containsKey('followed')) return jBool(map['followed']);
    } catch (_) {
      // 老服务端没有 is_followed，走下面的 followed 兜底
    }
    if (currentUserId.isEmpty) return false;
    try {
      final list = await followed(currentUserId);
      return list.any((u) => u.id == userId || u.idEncode == userId);
    } catch (_) {
      return false;
    }
  }

  static Future<List<FollowUser>> _followList(
    String path,
    String userId,
  ) async {
    final all = <FollowUser>[];
    var cursor = '';
    // 防御异常服务端一直返回 hasMore：最多翻 20 页。
    for (var page = 0; page < 20; page++) {
      final data = await _client.get(path, query: {
        'userId': userId,
        if (cursor.isNotEmpty) 'cursor': cursor,
      });
      all.addAll(_parseFollowUsers(data));
      final map = jMap(data);
      final next = jString(map['cursor']);
      final hasMore = jBool(map['hasMore']);
      if (!hasMore || next.isEmpty || next == cursor) break;
      cursor = next;
    }
    return all;
  }

  /// 兼容多种列表结构：
  ///   - bbs-go：data = {results: [UserInfo...], cursor, hasMore}
  ///   - 有的封装直接回数组
  ///   - 也可能回 {data: [...]} / {list: [...]} / {users: [...]}
  ///   - 极端情况回 userId -> user 的 map
  static List<FollowUser> _parseFollowUsers(dynamic data) {
    dynamic raw = data;
    if (raw is Map) {
      final map = jMap(raw);
      if (map['results'] is List) {
        raw = map['results'];
      } else if (map['list'] is List) {
        raw = map['list'];
      } else if (map['users'] is List) {
        raw = map['users'];
      } else if (map['data'] is List) {
        raw = map['data'];
      } else {
        raw = map.values.whereType<Map>().toList();
      }
    }
    if (raw is! List) return const [];
    final out = <FollowUser>[];
    for (final item in raw) {
      if (item is Map) out.add(FollowUser.fromJson(jMap(item)));
    }
    return out.where((u) => u.id.isNotEmpty).toList();
  }
}

/// 头条接口（/headline-api/*，和商城一样挂在 serviceBase 上）。
///
/// 榜单、点赞统计都在服务端自己的库里（见 headline.mjs），不走 bbs-go。
class HeadlineApi {
  HeadlineApi._();

  static final ApiClient _client = ApiClient(ApiConfig.serviceBase);

  /// 当前头条榜（最多 20 条，服务端按热度排好）。
  static Future<HeadlineFeed> feed() async {
    final data = await _client.get('/headline-api/feed');
    return HeadlineFeed.fromJson(jMap(data));
  }

  /// 进详情页上报一次浏览（服务端按账号 / IP+UA 五分钟去重）。
  static Future<HeadlineStat> view(String topicId) async {
    final data = await _client.postJson('/headline-api/view', {'topicId': topicId});
    return HeadlineStat.fromJson(jMap(data));
  }

  /// 点赞状态同步。真正的点赞动作仍走 [ForumApi.setTopicLike]。
  static Future<HeadlineStat> like(String topicId, {required bool like}) async {
    final data = await _client.postJson('/headline-api/like', {
      'topicId': topicId,
      'action': like ? 'like' : 'unlike',
    });
    return HeadlineStat.fromJson(jMap(data));
  }

  static Future<HeadlineStat> state(String topicId) async {
    final data = await _client.get(
      '/headline-api/state',
      query: {'topicId': topicId},
    );
    return HeadlineStat.fromJson(jMap(data));
  }
}

/// 商城 / 活动接口（独立服务，/shop-api/*、/activity-api/*）。
class ShopApi {
  ShopApi._();

  static final ApiClient _client = ApiClient(ApiConfig.serviceBase);

  /* ---------------- 推送注册 ---------------- */

  /// 上报推送 regId。
  ///
  /// 服务端拿这个值调厂商推送接口。同一用户换设备会覆盖旧值。
  static Future<void> savePushToken({
    required String regId,
    required String platform,
  }) async {
    await _client.postJson('/shop-api/push/token', {
      'regId': regId,
      'platform': platform,
    });
  }
  /* ---------------- 众测管理（仅管理员） ---------------- */

  /// 管理员拉反馈列表。stage 为空表示全部。
  static Future<({List<BetaItemBrief> items, int open, int done})> adminBetaList({
    String stage = '',
    String q = '',
  }) async {
    final data = await _client.get('/beta-api/admin/list', query: {
      if (stage.isNotEmpty) 'stage': stage,
      if (q.isNotEmpty) 'q': q,
    });
    final m = jMap(data);
    final items = (m['results'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(BetaItemBrief.fromJson)
        .toList();
    final stats = jMap(m['stats']);
    return (items: items, open: jInt(stats['open']), done: jInt(stats['done']));
  }

  /// 推进阶段。done 不能直接用这个（要走 reward / reject）。
  static Future<void> adminBetaStage(String id, String stage) async {
    await _client.postJson('/beta-api/admin/stage', {'id': id, 'stage': stage});
  }

  /// 定级并发积分。发完这条反馈就锁死（stage=done, paid=true）。
  static Future<int> adminBetaReward({
    required String id,
    required String level,
    String note = '',
  }) async {
    final data = await _client.postJson('/beta-api/admin/reward', {
      'id': id,
      'level': level,
      'note': note,
    });
    final g = jMap(jMap(data)['granted']);
    return jInt(g['gained']);
  }

  /// 管理员发通知（走众测通知链路，App 会弹成系统通知）。
  static Future<int> adminNotify({
    required String title,
    required String content,
    List<String> userIds = const [],
    bool toAll = false,
  }) async {
    final data = await _client.postJson('/beta-api/admin/notify', {
      'title': title,
      'content': content,
      'userIds': userIds,
      'toAll': toAll,
    });
    return jInt(jMap(data)['sent']);
  }
  /// 按「不发放」结案。
  static Future<void> adminBetaReject(String id, String reason) async {
    await _client.postJson('/beta-api/admin/reject', {'id': id, 'reason': reason});
  }


  static Future<ShopBootstrap> bootstrap({bool formal = false}) async {
    final data = await _client.get('/shop-api/bootstrap', formal: formal);
    return ShopBootstrap.fromJson(jMap(data));
  }

  /* ---------------- 个人签名 ---------------- */

  /// 读取某人的个人签名。GET `/shop-api/user/description?userId=xxx`。
  static Future<String> getDescription(String userId) async {
    final data = await _client.get(
      '/shop-api/user/description',
      query: {'userId': userId},
    );
    if (data is String) return data;
    return jString(jMap(data)['description']);
  }

  /// 保存自己的个人签名（需登录）。POST /shop-api/user/description。
  static Future<void> saveDescription(String description) async {
    await _client.postJson('/shop-api/user/description', {
      'description': description,
    });
  }

  static Future<ShopSelf> me({bool formal = false}) async {
    final data = await _client.get('/shop-api/me', formal: formal);
    return ShopSelf.fromJson(jMap(data));
  }

  static Future<RedeemResult> redeem({
    required String productId,
    String? gameId,
    bool formal = false,
  }) async {
    final body = <String, dynamic>{'productId': productId};
    if (gameId != null && gameId.trim().isNotEmpty) {
      body['gameId'] = gameId.trim();
    }
    final data = await _client.postJson('/shop-api/redeem', body, formal: formal);
    return RedeemResult.fromJson(jMap(data));
  }

  static Future<String> bindGame(String gameId) async {
    final data = await _client.postJson('/shop-api/bind-game', {
      'gameId': gameId.trim(),
    });
    return jString(jMap(data)['gameId']);
  }

  /* ---------------- 主题色 ---------------- */

  /// 列出可用主题 + 当前用户已解锁的。
  static Future<Map<String, dynamic>> themes() async {
    final data = await _client.get('/shop-api/themes');
    return jMap(data);
  }

  /// 花积分解锁主题。返回 {already: bool} 或 {points: int, themeId}。
  static Future<Map<String, dynamic>> unlockTheme({required String themeId}) async {
    final data = await _client.postJson('/shop-api/theme/unlock', {
      'themeId': themeId,
    });
    return jMap(data);
  }

  /* ---------------- 下载中心 ---------------- */

  /// 读取补丁更新日志。
  static Future<Map<String, dynamic>> patchNotes({
    required String version,
    String patch = 'latest',
  }) async {
    final data = await _client.get(
      '/download-api/patch-notes?version=${Uri.encodeQueryComponent(version)}&patch=${Uri.encodeQueryComponent(patch)}',
    );
    return jMap(data);
  }

  /* ---------------- 身份牌 ---------------- */

  /// 我持有的身份牌 + 当前佩戴哪一块。
  static Future<({List<UserBadge> badges, String wornId})> myBadges() async {
    final data = await _client.get('/shop-api/badges/mine');
    final map = jMap(data);
    final list = (map['badges'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(UserBadge.fromJson)
        .toList();
    return (badges: list, wornId: jString(map['wornId']));
  }

  /// 佩戴某块牌。传空串表示摘下。
  static Future<String> wearBadge(String badgeId) async {
    final data = await _client.postJson('/shop-api/badges/wear', {
      'badgeId': badgeId,
    });
    return jString(jMap(data)['wornId']);
  }

  /// 批量查一批用户佩戴的牌（公开接口，不需要登录）。
  ///
  /// 返回 userId → UserBadge。没佩戴的人不在 map 里。
  static Future<Map<String, UserBadge>> badgesOf(List<String> userIds) async {
    if (userIds.isEmpty) return const {};
    final q = userIds.take(100).join(',');
    final data = await _client.get(
      '/shop-api/badges/of?userIds=${Uri.encodeQueryComponent(q)}',
    );
    final map = jMap(jMap(data)['map']);
    return map.map(
      (k, v) => MapEntry(k, UserBadge.fromJson(jMap(v))),
    );
  }

  /* ---------------- 管理后台（仅 owner） ---------------- */

  /// 我是不是管理员 / 站长。由服务端判定，不看本地 roles。
  static Future<({bool isStaff, bool isOwner})> whoami() async {
    final data = await _client.get('/shop-api/whoami');
    final m = jMap(data);
    return (isStaff: jBool(m['isStaff']), isOwner: jBool(m['isOwner']));
  }

  /// 搜索用户（管理员用，按昵称或用户名）。
  ///
  /// 走 bbs-go 的 /api/admin/user/list，只有站长 token 能调。
  /// 返回的 idEncode 才是发身份牌要用的 userId。
  static Future<List<AdminUserRow>> searchUsers(String keyword) async {
    final data = await _client.get(
      '/shop-api/admin/users?q=${Uri.encodeQueryComponent(keyword)}',
    );
    final m = jMap(data);
    final list = (m['users'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AdminUserRow.fromJson)
        .toList();
    return list;
  }
  /// 全部身份牌（管理视图，含备注和佩戴状态）。
  static Future<({List<AdminBadgeRow> badges, List<BadgeColorOption> colors})>
      adminBadges() async {
    final data = await _client.get('/shop-api/admin/badges');
    final m = jMap(data);
    final list = (m['badges'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AdminBadgeRow.fromJson)
        .toList();
    final colors = (m['colors'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(BadgeColorOption.fromJson)
        .toList();
    return (badges: list, colors: colors);
  }

  static Future<void> grantBadge({
    required String userId,
    required String text,
    String emoji = '',
    String color = 'blue',
    String note = '',
  }) async {
    await _client.postJson('/shop-api/admin/badge/grant', {
      'userId': userId,
      'text': text,
      'emoji': emoji,
      'color': color,
      'note': note,
    });
  }

  static Future<void> revokeBadge(String badgeId) async {
    await _client.postJson('/shop-api/admin/badge/revoke', {'badgeId': badgeId});
  }

  /// 三个开关的当前状态。
  ///
  /// 直接调各模块自己的管理接口——它们已经有完整的读写能力，
  /// 不必在 shop.mjs 里再聚合一层（那样要跨模块 import 状态，
  /// 容易把模块耦合搞乱）。
  static Future<AdminSwitches> adminSwitches() async {
    final friend = jMap(await _client.get('/friend-api/admin/state'));
    final maint = jMap(await _client.get('/maintenance-api/admin/state'));
    return AdminSwitches(
      friendEnabled: jBool(friend['enabled']),
      appEnabled: jBool(friend['appEnabled']),
      maintenanceOn: jBool(maint['enabled']),
    );
  }

  static Future<void> setFriendEnabled(bool v) async {
    await _client.postJson('/friend-api/admin/enabled', {'enabled': v});
  }

  static Future<void> setFriendAppEnabled(bool v) async {
    await _client.postJson('/friend-api/admin/app-enabled', {'appEnabled': v});
  }

  static Future<void> setMaintenance(bool v) async {
    await _client.postJson('/maintenance-api/admin/set', {'enabled': v});
  }

  /// 最近的管理操作。
  static Future<List<AdminAuditRow>> adminAudit(int limit) async {
    final data = await _client.get('/admin-api/audit?limit=$limit');
    final list = (data as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AdminAuditRow.fromJson)
        .toList();
    return list;
  }

  /* ---------------- 活动管理：横幅 / 问卷 / 禁言 ---------------- */

  static Future<List<Map<String, dynamic>>> adminBanners() async {
    final data = jMap(await _client.get('/admin-api/activity/admin/banners'));
    return jList(data['banners']).whereType<Map<String, dynamic>>().toList();
  }

  static Future<void> saveBanner(Map<String, dynamic> body) async {
    await _client.postJson('/admin-api/activity/admin/banner/save', body);
  }

  static Future<void> deleteBanner(String id) async {
    await _client.postJson('/admin-api/activity/admin/banner/delete', {'id': id});
  }

  static Future<void> reorderBanners(List<String> ids) async {
    await _client.postJson('/admin-api/activity/admin/banner/reorder', {'ids': ids});
  }

  static Future<Map<String, dynamic>> adminSurvey({String activityId = ''}) async {
    final data = await _client.get(
      '/admin-api/activity/admin/survey',
      query: {'activityId': activityId},
    );
    return jMap(data);
  }

  static Future<void> saveSurvey(Map<String, dynamic> body) async {
    await _client.postJson('/admin-api/activity/admin/survey/save', body);
  }

  /// 导出问卷 CSV（UTF-8 BOM，Excel 直接打开）。
  static Future<String> exportSurveyCsv(String activityId) async {
    return _client.getText(
      '/admin-api/activity/admin/survey/export?activityId=${Uri.encodeQueryComponent(activityId)}',
    );
  }

  static Future<List<Map<String, dynamic>>> adminMutes() async {
    final data = jMap(await _client.get('/admin-api/activity/admin/mutes'));
    return jList(data['mutes']).whereType<Map<String, dynamic>>().toList();
  }

  static Future<void> muteUser({
    required String userId,
    required int days,
    String reason = '',
    String nickname = '',
  }) async {
    await _client.postJson('/admin-api/activity/admin/mute', {
      'userId': userId,
      'days': days,
      'reason': reason,
      'nickname': nickname,
    });
  }

  static Future<void> unmuteUser(String userId) async {
    await _client.postJson('/admin-api/activity/admin/mute/delete', {
      'userId': userId,
    });
  }
  static Future<CheckinState> checkinState({bool formal = false}) async {
    final data = await _client.get('/activity-api/checkin', formal: formal);
    return CheckinState.fromJson(jMap(data));
  }

  static Future<CheckinState> checkin({bool formal = false}) async {
    final data = await _client.postJson('/activity-api/checkin', const {}, formal: formal);
    return CheckinState.fromJson(jMap(data));
  }

  /// 用补签卡补最近一个断掉的缺口。服务端挑「最佳缺口日」，
  /// 响应里带 makeupDay（补的是哪天）和 cardsLeft（还剩几张卡）。
  static Future<({CheckinState state, String day, int cardsLeft})> makeup({bool formal = false}) async {
    final data = jMap(await _client.postJson('/activity-api/makeup', const {}, formal: formal));
    return (
      state: CheckinState.fromJson(data),
      day: jString(data['makeupDay']),
      cardsLeft: jInt(data['cardsLeft']),
    );
  }

  /// 活动大厅启动数据：活动列表 + 当前签到状态（/activity-api/bootstrap）。
  static Future<ActivityBootstrap> activityBootstrap() async {
    final data = await _client.get('/activity-api/bootstrap');
    return ActivityBootstrap.fromJson(jMap(data));
  }

  /// 首页横幅（网络托管，图片在 /activity-api/file/）。
  static Future<List<HomeBanner>> homeBanners() async {
    final data = await _client.get('/activity-api/banners');
    return jList(jMap(data)['banners'])
        .whereType<Map<String, dynamic>>()
        .map(HomeBanner.fromJson)
        .toList();
  }

  /// 提交问卷。
  /// [answers]：{ 题目id: '选项' | ['选项1','选项2'] | '填空文本' }
  static Future<void> submitSurvey({
    required String activityId,
    required Map<String, dynamic> answers,
  }) async {
    await _client.postJson('/activity-api/survey/submit', {
      'activityId': activityId,
      'answers': answers,
    });
  }

  /// 热更新礼包。服务端按「账号 + 活动编号」幂等，重复调用只会回 already。
  static Future<RewardClaim> claimReward({
    required String campaign,
    required String proof,
    required String version,
  }) async {
    final data = await _client.postJson('/shop-api/reward/claim', {
      'campaign': campaign,
      'proof': proof,
      'version': version,
    });
    return RewardClaim.fromJson(jMap(data));
  }

  /* ---------------- 商城管理 admin ---------------- */

  /// 返回 { products: [...], site: {...} }
  static Future<Map<String, dynamic>> adminProducts() async {
    final data = await _client.get('/shop-api/admin/products');
    return jMap(data);
  }

  static Future<void> adminProductSave(Map<String, dynamic> body) async {
    await _client.postJson('/shop-api/admin/product/save', body);
  }

  static Future<void> adminProductShelf({required String id, required String action}) async {
    await _client.postJson('/shop-api/admin/product/shelf', {'id': id, 'action': action});
  }

  static Future<void> adminProductRemove(String id) async {
    await _client.postJson('/shop-api/admin/product/remove', {'id': id});
  }

  /// 返回 { orders: [...], pendingDeliver: N }
  static Future<Map<String, dynamic>> adminOrders({String deliver = ''}) async {
    final data = await _client.get('/shop-api/admin/orders${deliver.isNotEmpty ? '?deliver=$deliver' : ''}');
    return jMap(data);
  }

  static Future<void> adminOrderStatus({required String id, required String status}) async {
    await _client.postJson('/shop-api/admin/order/status', {'id': id, 'status': status});
  }

  static Future<void> adminOrderDeliver({required String id, required String tracking}) async {
    await _client.postJson('/shop-api/admin/order/deliver', {'id': id, 'tracking': tracking});
  }

  /// 返回 { wallets: [...], total: N }
  static Future<Map<String, dynamic>> adminWallets() async {
    final data = await _client.get('/shop-api/admin/wallets');
    return jMap(data);
  }

  /// 返回 { users: [...] }
  static Future<Map<String, dynamic>> adminUsers({String q = ''}) async {
    final data = await _client.get('/shop-api/admin/users${q.isNotEmpty ? '?q=${Uri.encodeQueryComponent(q)}' : ''}');
    return jMap(data);
  }

  /// mode: 'delta' 加减 / 'set' 设定；value 整数
  static Future<void> adminPointsAdjust({
    required int userId,
    required String mode,
    required int value,
    required String reason,
  }) async {
    await _client.postJson('/shop-api/admin/points', {
      'userId': userId,
      'mode': mode,
      'value': value,
      'reason': reason,
    });
  }

  static Future<void> adminMakeupAdjust({required int userId, required int cards}) async {
    await _client.postJson('/shop-api/admin/makeup', {'userId': userId, 'cards': cards});
  }

  /// 返回 { leveling, tiers, list }
  static Future<Map<String, dynamic>> adminLevel() async {
    final data = await _client.get('/shop-api/admin/level');
    return jMap(data);
  }

  static Future<void> adminLevelAdjust({
    required int userId,
    required String mode,
    required int value,
  }) async {
    await _client.postJson('/shop-api/admin/level/adjust', {
      'userId': userId,
      'mode': mode,
      'value': value,
    });
  }

  /// body: { makeupMonthlyLimit?, welcomePoints?, leveling: { enabled?, decayDays?, decayPercent? } }
  static Future<void> adminConfig(Map<String, dynamic> body) async {
    await _client.postJson('/shop-api/admin/config', body);
  }

  /* ---------------- 运维（admin-api/ops） ---------------- */

  /// 定时备份运行状态。
  static Future<Map<String, dynamic>> opsStatus() async {
    return jMap(await _client.get('/admin-api/ops/status'));
  }

  /// 手动触发一次备份。
  static Future<Map<String, dynamic>> opsBackup() async {
    return jMap(await _client.postJson('/admin-api/ops/backup', {}));
  }

  /// 列出所有备份文件。
  static Future<List<dynamic>> opsBackups() async {
    final d = await _client.get('/admin-api/ops/backups');
    final r = jMap(d);
    return (r['list'] ?? r['backups'] ?? r['data'] ?? []) as List<dynamic>;
  }

  /// 回档到指定备份。
  static Future<Map<String, dynamic>> opsRestore({required String name}) async {
    return jMap(await _client.postJson('/admin-api/ops/restore', {'name': name}));
  }

  /// 重启后端。
  static Future<Map<String, dynamic>> opsRestart() async {
    return jMap(await _client.postJson('/admin-api/ops/restart', {}));
  }
}

/// 众测接口（/beta-api/*）。目前只用到通知，用来喂系统通知栏。
class BetaApi {
  BetaApi._();

  static final ApiClient _client = ApiClient(ApiConfig.serviceBase);

  /// 我的通知（需要登录）。按时间倒序，最多 60 条。
  static Future<BetaNoticeFeed> notices() async {
    final data = await _client.get('/beta-api/notices');
    return BetaNoticeFeed.fromJson(jMap(data));
  }

  /// 众测平台启动数据（配置 / 阶段 / 定级 / 统计）。
  static Future<BetaBootstrap> bootstrap() async {
    final data = await _client.get('/beta-api/bootstrap');
    return BetaBootstrap.fromJson(jMap(data));
  }

  /// 全局暗水印配置（公开）。
  static Future<BetaWatermarkConfig> watermarkConfig() async {
    final data = await _client.get('/beta-api/config', query: const {});
    return BetaWatermarkConfig.fromJson(jMap(data));
  }

  /// 反馈列表。公开，不带正文。
  static Future<BetaListPage> list({
    String stage = '',
    String projectId = '',
    bool mine = false,
    int cursor = 0,
  }) async {
    final data = await _client.get('/beta-api/list', query: {
      'stage': stage,
      'project': projectId,
      'mine': mine ? '1' : '',
      'cursor': cursor,
    });
    return BetaListPage.fromJson(jMap(data));
  }

  /// 反馈详情（正文公开，联系方式只有本人/管理员能看到）。
  static Future<BetaItemDetail> item(String id) async {
    final data = await _client.get('/beta-api/item', query: {'id': id});
    return BetaItemDetail.fromJson(jMap(data));
  }

  /// 段位（Lv1-7）。正式服资料页也读这一份；不传 userId 时取当前登录用户。
  static Future<BetaRank> rank({String userId = ''}) async {
    final data = await _client.get('/beta-api/rank', query: {'userId': userId});
    return BetaRank.fromJson(jMap(data));
  }

  /// 提交反馈。[revisitOf] 是可选关联的原反馈 id（回访场景）。
  static Future<void> submit({
    required String title,
    required String content,
    String projectId = 'general',
    String steps = '',
    String expect = '',
    String device = '',
    String contact = '',
    List<String> images = const [],
    String revisitOf = '',
  }) async {
    await _client.postJson('/beta-api/submit', {
      'title': title,
      'content': content,
      'projectId': projectId,
      'steps': steps,
      'expect': expect,
      'device': device,
      'contact': contact,
      'images': images,
      'revisitOf': revisitOf,
    });
  }

  /// 撤回自己的未结案反馈（撤回后可修改再提交）。
  static Future<BetaItemDetail> withdraw(String id) async {
    final data = await _client.postJson('/beta-api/withdraw', {'id': id});
    return BetaItemDetail.fromJson(jMap(data));
  }

  /// 修改并重新提交（仅撤回状态）。
  static Future<BetaItemDetail> update({
    required String id,
    required String title,
    required String content,
    String projectId = 'general',
    String steps = '',
    String expect = '',
    String device = '',
    String contact = '',
    List<String> images = const [],
  }) async {
    final data = await _client.postJson('/beta-api/update', {
      'id': id,
      'title': title,
      'content': content,
      'projectId': projectId,
      'steps': steps,
      'expect': expect,
      'device': device,
      'contact': contact,
      'images': images,
    });
    return BetaItemDetail.fromJson(jMap(data));
  }

  /* ---- 管理端 ---- */

  /// 管理端反馈列表（全部）。
  static Future<BetaListPage> adminList({
    String stage = '',
    String projectId = '',
  }) async {
    final data = await _client.get('/beta-api/admin/list', query: {
      'stage': stage,
      'project': projectId,
    });
    return BetaListPage.fromJson(jMap(data));
  }

  /// 项目列表（含成员）。
  static Future<List<BetaProject>> adminProjects() async {
    final data = await _client.get('/beta-api/admin/projects', query: const {});
    final map = jMap(data);
    return jList(map['results'])
        .whereType<Map<String, dynamic>>()
        .map(BetaProject.fromJson)
        .toList();
  }

  static Future<void> createProject({
    required String name,
    String desc = '',
    String visibility = 'public',
  }) async {
    await _client.postJson('/beta-api/admin/project/create', {
      'name': name,
      'desc': desc,
      'visibility': visibility,
    });
  }

  static Future<void> updateProject({
    required String id,
    String? name,
    String? desc,
    String? visibility,
  }) async {
    await _client.postJson('/beta-api/admin/project/update', {
      'id': id,
      if (name != null) 'name': name,
      if (desc != null) 'desc': desc,
      if (visibility != null) 'visibility': visibility,
    });
  }

  static Future<void> deleteProject(String id) async {
    await _client.postJson('/beta-api/admin/project/delete', {'id': id});
  }

  static Future<void> projectMember({
    required String projectId,
    required String userId,
    bool remove = false,
    String nickname = '',
  }) async {
    await _client.postJson('/beta-api/admin/project/members', {
      'id': projectId,
      'userId': userId,
      'nickname': nickname,
      'action': remove ? 'remove' : 'add',
    });
  }

  /// 管理员回复。
  static Future<BetaItemDetail> adminReply(String id, String content) async {
    final data = await _client.postJson('/beta-api/admin/reply', {
      'id': id,
      'content': content,
    });
    return BetaItemDetail.fromJson(jMap(data)['item'] as Map<String, dynamic>);
  }

  /// 积分发放 / 撤回 / 改档（level 为空字符串表示撤回），reason 必填公开。
  static Future<void> adminPoints({
    required String id,
    String? level,
    int? delta,
    required String reason,
  }) async {
    await _client.postJson('/beta-api/admin/points', {
      'id': id,
      if (level != null) 'level': level,
      if (delta != null) 'delta': delta,
      'reason': reason,
    });
  }

  /// 暗水印开关（管理端）。
  static Future<void> adminWatermark({
    bool? enabled,
    int? minVersionCode,
    double? opacity,
    double? rotate,
    int? gap,
  }) async {
    await _client.postJson('/beta-api/admin/watermark', {
      if (enabled != null) 'enabled': enabled,
      if (minVersionCode != null) 'minVersionCode': minVersionCode,
      if (opacity != null) 'opacity': opacity,
      if (rotate != null) 'rotate': rotate,
      if (gap != null) 'gap': gap,
    });
  }

  /// 把（某条或全部）通知标成已读。
  static Future<void> noticesRead({String id = ''}) async {
    await _client.postJson('/beta-api/notices/read', {'id': id});
  }
}

/// 下载中心接口（/download-api/*，同样挂在 serviceBase = 30456）。
///
/// 下载分两步，和网页版完全一致：
///   1. POST /download-api/ticket 带 X-User-Token 换一张一次性票据
///      （这一步在 App 内做，浏览器没有登录态，换来才能保留内测资格）；
///   2. 浏览器打开 /download-api/go?t=<票据>，服务端校验后 302 到真实地址。
/// 真实下载链接从不出现在 bootstrap 响应里，客户端也不要去猜 v.url。
class DownloadApi {
  DownloadApi._();

  static final ApiClient _client = ApiClient(ApiConfig.serviceBase);

  /// 启动数据：站点文案、渠道、当前用户可见的版本列表、被挡掉的数量。
  static Future<DownloadBootstrap> bootstrap() async {
    final data = await _client.get('/download-api/bootstrap');
    return DownloadBootstrap.fromJson(jMap(data));
  }

  /// 换一次性下载票据。服务端会再校验一次可见性，没资格直接 403。
  static Future<String> ticket(String id) async {
    final data = await _client.postJson('/download-api/ticket', {'id': id});
    final ticket = jString(jMap(data)['ticket']);
    if (ticket.isEmpty) throw ApiException('下载凭证获取失败，请稍后重试');
    return ticket;
  }

  /// 交给外部浏览器的地址（票据一次性、默认 2 分钟有效）。
  static String goUrl(String ticket) {
    return '${ApiConfig.serviceBase}/download-api/go?t=${Uri.encodeComponent(ticket)}';
  }

  /// 网页版下载中心，用于「在网页里看看」等辅助入口。
  static String get pageUrl => '${ApiConfig.serviceBase}/download';

  /* ---------------- 版本管理 admin ---------------- */

  static Future<Map<String, dynamic>> adminBootstrap() async {
    final data = await _client.get('/download-api/admin/bootstrap');
    return jMap(data);
  }

  /// 返回 { versions: [...], stats: {...} }
  static Future<Map<String, dynamic>> adminList({String channel = '', String platform = ''}) async {
    final params = <String>[];
    if (channel.isNotEmpty) params.add('channel=$channel');
    if (platform.isNotEmpty) params.add('platform=$platform');
    final data = await _client.get('/download-api/admin/list${params.isNotEmpty ? '?${params.join('&')}' : ''}');
    return jMap(data);
  }

  static Future<void> adminVersionSave(Map<String, dynamic> body) async {
    await _client.postJson('/download-api/admin/version/save', body);
  }

  static Future<void> adminVersionRemove(String id) async {
    await _client.postJson('/download-api/admin/version/remove', {'id': id});
  }

  static Future<void> adminVersionPublish({required String id, required bool published}) async {
    await _client.postJson('/download-api/admin/version/publish', {'id': id, 'published': published});
  }

  /// 返回 { diffs: [...] }
  static Future<Map<String, dynamic>> adminDiffList() async {
    final data = await _client.get('/download-api/admin/diff/list');
    return jMap(data);
  }
}

/// 管理后台用的数据行。
class AdminBadgeRow {
  const AdminBadgeRow({
    required this.id,
    required this.userId,
    required this.text,
    required this.emoji,
    required this.color,
    required this.note,
    required this.worn,
  });

  final String id;
  final String userId;
  final String text;
  final String emoji;
  final String color;
  final String note;
  final bool worn;

  factory AdminBadgeRow.fromJson(Map<String, dynamic> j) => AdminBadgeRow(
        id: jString(j['id']),
        userId: jString(j['userId']),
        text: jString(j['text']),
        emoji: jString(j['emoji']),
        color: jString(j['color']).isEmpty ? 'blue' : jString(j['color']),
        note: jString(j['note']),
        worn: jBool(j['worn']),
      );
}

class BadgeColorOption {
  const BadgeColorOption({required this.key, required this.label, required this.emoji});
  final String key;
  final String label;
  final String emoji;

  factory BadgeColorOption.fromJson(Map<String, dynamic> j) => BadgeColorOption(
        key: jString(j['key']),
        label: jString(j['label']),
        emoji: jString(j['emoji']),
      );
}

class AdminSwitches {
  const AdminSwitches({
    required this.friendEnabled,
    required this.appEnabled,
    required this.maintenanceOn,
  });

  final bool friendEnabled;
  final bool appEnabled;
  final bool maintenanceOn;
}

class AdminAuditRow {
  const AdminAuditRow({
    required this.id,
    required this.at,
    required this.actor,
    required this.module,
    required this.action,
    required this.detail,
  });

  final String id;
  final int at;
  final String actor;
  final String module;
  final String action;
  final String detail;

  factory AdminAuditRow.fromJson(Map<String, dynamic> j) => AdminAuditRow(
        id: jString(j['id']),
        at: jInt(j['at']),
        actor: jString(j['actor']),
        module: jString(j['module']),
        action: jString(j['action']),
        detail: jString(j['detail']),
      );
}

/// 管理员搜索用户时的一行。
class AdminUserRow {
  const AdminUserRow({
    required this.id,
    required this.idEncode,
    required this.nickname,
    required this.username,
    required this.avatar,
  });

  final String id;
  /// 发身份牌 / 加好友用的 userId（bbs-go 对外的加密 id）
  final String idEncode;
  final String nickname;
  final String username;
  final String avatar;

  String get display => nickname.isNotEmpty ? nickname : (username.isNotEmpty ? username : idEncode);

  factory AdminUserRow.fromJson(Map<String, dynamic> j) => AdminUserRow(
        id: jString(j['id']),
        idEncode: jString(j['idEncode']),
        nickname: jString(j['nickname']),
        username: jString(j['username']),
        avatar: jString(j['avatar']),
      );
}

/// 关注 / 粉丝列表里的用户摘要。
///
/// bbs-go 的 UserInfo 直接把 id（已编码）、nickname、avatar 平铺在 data.results
/// 的每一项里；这里也兼容 `{user: {...}}` 这种包了一层的结构。
class FollowUser {
  const FollowUser({
    required this.id,
    required this.idEncode,
    required this.nickname,
    required this.avatar,
    this.description = '',
    this.fansCount = 0,
    this.followCount = 0,
    this.followed = false,
  });

  final String id;
  final String idEncode;
  final String nickname;
  final String avatar;
  final String description;
  final int fansCount;
  final int followCount;
  final bool followed;

  String get displayName => nickname.isNotEmpty ? nickname : id;

  factory FollowUser.fromJson(Map<String, dynamic> json) {
    var map = json;
    // 兼容 {user: {...}} / {data: {...}}。
    final wrapped = jMap(json['user']);
    if (wrapped.isNotEmpty) {
      map = wrapped;
    } else {
      final data = jMap(json['data']);
      if (data.isNotEmpty) map = data;
    }
    final id = jString(map['id']);
    return FollowUser(
      id: id,
      idEncode: jString(map['idEncode']).isEmpty
          ? id
          : jString(map['idEncode']),
      nickname: jString(map['nickname']),
      avatar: jString(map['avatar']),
      description: jString(map['description']),
      fansCount: jInt(map['fansCount']),
      followCount: jInt(map['followCount']),
      followed: jBool(map['followed']),
    );
  }
}
