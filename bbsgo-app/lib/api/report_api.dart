import 'client.dart';
import 'config.dart';

/// 举报接口（/report-api/*）。
///
/// 和帖子详情走同一套域名与前缀：ForumApi 用的是 [ApiConfig.forumBase]，
/// 测试包由 ApiClient 自动加 /ts-api 前缀，这里同样不传 formal。
class ReportApi {
  ReportApi._();

  static final ApiClient _client = ApiClient(ApiConfig.forumBase);

  /// 提交举报。返回服务端生成的举报记录 id（未返回时为空串）。
  ///
  /// 契约：POST /report-api/submit
  /// body: {targetType, targetId, targetTitle, reason, detail}
  /// 返回：{success: true, data: {id: "..."}}
  static Future<String> submit({
    required String targetType,
    required String targetId,
    required String targetTitle,
    required String reason,
    String detail = '',
  }) async {
    final data = await _client.postJson('/report-api/submit', {
      'targetType': targetType,
      'targetId': targetId,
      'targetTitle': targetTitle,
      'reason': reason,
      'detail': detail,
    }, formal: true);
    if (data is Map<String, dynamic>) {
      final id = data['id'];
      return id == null ? '' : id.toString();
    }
    return '';
  }
}
