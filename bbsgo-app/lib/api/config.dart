/// 后端地址集中配置。
///
/// 论坛接口走 [forumBase]（bbs-go 服务，路径前缀 /api/*），
/// 商城 / 活动接口走 [serviceBase]（同源另一端口，前缀 /shop-api/*、/activity-api/*）。
///
/// 换服务器时只改这两个常量即可；也可以在构建时用
/// `flutter build apk --dart-define=BBSGO_FORUM_BASE=http://x.x.x.x:30455`
/// 覆盖，不用改代码。
class ApiConfig {
  const ApiConfig._();

  /// 测试服构建：同一份代码，构建时加 `--dart-define=BBSGO_TEST_BUILD=true`。
  /// 测试包固定版本 8.8.8，所有业务接口走 /ts-api 入口，数据落在测试服独立库。
  static const bool testMode =
      bool.fromEnvironment('BBSGO_TEST_BUILD', defaultValue: false);

  /// 业务接口路径前缀：测试构建统一加 /ts-api。
  /// 图片（media/serviceMedia）不加，继续用正式服原地址。
  static String apiPath(String path) =>
      testMode && path.startsWith('/') ? '/ts-api$path' : path;

  static const String forumBase = String.fromEnvironment(
    'BBSGO_FORUM_BASE',
    defaultValue: 'http://61.164.242.190:30455',
  );

  static const String serviceBase = String.fromEnvironment(
    'BBSGO_SERVICE_BASE',
    defaultValue: 'http://61.164.242.190:30456',
  );

  /// 论坛网页版地址（bbs-go 自带页面，帖子路径 `/topic/<id>`）。
  ///
  /// 不能复用 [forumBase]：30455 是 App 的旁路网关，只代理 /api、/res，
  /// 直接打开 /topic/... 不会渲染帖子。
  static const String webBase = String.fromEnvironment(
    'BBSGO_WEB_BASE',
    defaultValue: 'http://61.164.242.190:30457',
  );

  /// 把接口里的相对路径（/res/uploads/...）补成完整图片地址。
  static String media(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    if (raw.startsWith('http://') ||
        raw.startsWith('https://') ||
        raw.startsWith('data:')) {
      return raw;
    }
    return '$forumBase${raw.startsWith('/') ? raw : '/$raw'}';
  }

  /// 众测 / 活动接口返回的相对路径（如 /beta-api/file/xxx）走 serviceBase，
  /// 不是论坛的 forumBase。
  static String serviceMedia(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    if (raw.startsWith('http://') ||
        raw.startsWith('https://') ||
        raw.startsWith('data:')) {
      return raw;
    }
    return '$serviceBase${raw.startsWith('/') ? raw : '/$raw'}';
  }
}
