import 'client.dart';
import 'config.dart';
import '../models/json.dart';
import '../models/testserver.dart';

/// 测试专区接口（/testserver-api/*）。
///
/// 只有测试服构建（[ApiConfig.testMode]）才用得到；ApiClient 会自动给路径加
/// /ts-api 前缀，并带上 X-Env / X-App-Version 头。
class TestServerApi {
  TestServerApi._();

  static final ApiClient _client = ApiClient(ApiConfig.serviceBase);

  /// 我是谁：是否白名单、专区文案、热更版本、参加的项目。
  static Future<TsMe> me() async {
    final data = await _client.get('/testserver-api/me');
    return TsMe.fromJson(jMap(data));
  }

  /// 某个项目、某个子栏下的帖子列表。
  static Future<List<TsPostBrief>> posts({
    required String projectId,
    required String section,
  }) async {
    final data = await _client.get('/testserver-api/posts', query: {
      'project': projectId,
      'section': section,
    });
    final map = jMap(data);
    return jList(map['results'])
        .whereType<Map<String, dynamic>>()
        .map(TsPostBrief.fromJson)
        .toList();
  }

  /// 帖子详情（正文 + 按钮）。
  static Future<TsPost> post(String id) async {
    final data = await _client.get('/testserver-api/post', query: {'id': id});
    return TsPost.fromJson(jMap(data));
  }

  /// 确认一条帖子（服务端按用户去重），返回当前确认人数。
  static Future<int> confirmPost(String postId) async {
    final data = await _client.postJson('/testserver-api/post/confirm', {'postId': postId});
    return jInt(jMap(data)['count']);
  }

  /// 在线心跳：上报当前平台（android / ios / other）。
  static Future<void> presence(String platform) async {
    await _client.postJson('/testserver-api/presence', {'platform': platform});
  }

  /* ---------------- 众测反馈（测试项目内） ---------------- */

  /// 我在某个测试项目下提交的反馈。
  static Future<List<TsFeedback>> feedbackList({String projectId = ''}) async {
    final data = await _client.get('/testserver-api/feedback/list', query: {
      'project': projectId,
    });
    final map = jMap(data);
    return jList(map['results'])
        .whereType<Map<String, dynamic>>()
        .map(TsFeedback.fromJson)
        .toList();
  }

  /// 我「待回访」的原反馈，用于提交新反馈时关联。
  static Future<List<TsRevisitOption>> revisitables() async {
    final data = await _client.get('/testserver-api/feedback/revisitables');
    final map = jMap(data);
    return jList(map['results'])
        .whereType<Map<String, dynamic>>()
        .map(TsRevisitOption.fromJson)
        .toList();
  }

  /// 提交一条众测反馈；[revisitOf] 非空时关联原反馈并触发回访结算。
  /// [kind] 为反馈类型：forum（论坛 bug）/ game（游戏 bug），空表示未选择。
  static Future<TsFeedback> submitFeedback({
    required String projectId,
    required String title,
    required String content,
    String steps = '',
    String device = '',
    String contact = '',
    List<String> images = const [],
    String revisitOf = '',
    String kind = '',
  }) async {
    final data = await _client.postJson('/testserver-api/feedback/save', {
      'projectId': projectId,
      'title': title,
      'content': content,
      'steps': steps,
      'device': device,
      'contact': contact,
      'images': images,
      'revisitOf': revisitOf,
      'kind': kind,
    });
    return TsFeedback.fromJson(jMap(jMap(data)['feedback']));
  }
}
