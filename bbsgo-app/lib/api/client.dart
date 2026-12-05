import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'api_exception.dart';
import 'config.dart';
import 'token_store.dart';
import '../config/app_version.dart';

/// 统一 HTTP 客户端：
/// - 自动带 X-User-Token
/// - 解析 { success, data, message, errorCode } 信封
/// - success=false 时抛 ApiException(message)
/// - errorCode=1 时清 token 并通知全局（回到未登录态）
class ApiClient {
  ApiClient(this.base);

  final String base;

  static const Duration _timeout = Duration(seconds: 25);

  /// 上传单张图片可能几 MB，25 秒不够，单独给 90 秒。
  static const Duration _uploadTimeout = Duration(seconds: 90);  static final http.Client _http = http.Client();

  /// token 失效回调，由 Session 注册。
  static void Function()? onUnauthorized;

  /// 测试服越权（errorCode 40301）回调：弹窗并跳下载中心。
  static void Function()? onTestAccessDenied;

  Uri _uri(String path, [Map<String, dynamic>? query, bool formal = false]) {
    final resolved = formal ? path : ApiConfig.apiPath(path);
    final uri = Uri.parse('$base$resolved');
    if (query == null || query.isEmpty) return uri;
    final params = <String, String>{};
    query.forEach((key, value) {
      if (value == null) return;
      final text = value.toString();
      if (text.isEmpty) return;
      params[key] = text;
    });
    if (params.isEmpty) return uri;
    return uri.replace(queryParameters: {...uri.queryParameters, ...params});
  }

  Map<String, String> _headers({bool json = false}) {
    final headers = <String, String>{
      'Accept': 'application/json',
      // 标明请求来自 App。服务端据此区分「Web 端好友已上线」和
      // 「App 端入口是否放出来」，两者用不同的开关控制。
      'X-Client': 'app',
    };
    final token = TokenStore.token;
    if (token != null && token.isNotEmpty) headers['X-User-Token'] = token;
    if (ApiConfig.testMode) {
      headers['X-Env'] = 'test';
      headers['X-App-Version'] = kAppVersion;
    }
    if (json) headers['Content-Type'] = 'application/json; charset=utf-8';
    return headers;
  }

  /// [formal] 为 true 时不加测试服的 /ts-api 前缀，直接走正式服接口
  /// （测试包的「正式服商城」用）。
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? query,
    bool formal = false,
  }) async {
    return _handle(
      () => _http
          .get(_uri(path, query, formal), headers: _headers())
          .timeout(_timeout),
    );
  }

  /// 拉纯文本（CSV 导出等非 JSON 接口）。非 2xx 时尽量解析信封里的 message。
  Future<String> getText(String path, {Map<String, dynamic>? query}) async {
    http.Response response;
    try {
      response = await _http
          .get(_uri(path, query), headers: _headers())
          .timeout(_timeout);
    } on TimeoutException {
      throw NetworkException('网络连接超时，请稍后重试');
    } on SocketException {
      throw NetworkException();
    } on http.ClientException {
      throw NetworkException();
    }

    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = '';
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) {
          message = (decoded['message'] ?? '').toString();
        }
      } catch (_) {}
      throw ApiException(
        message.isEmpty ? '请求失败 (HTTP ${response.statusCode})' : message,
        status: response.statusCode,
      );
    }
    return text;
  }

  Future<dynamic> postJson(
    String path,
    Map<String, dynamic> body, {
    bool formal = false,
    Map<String, dynamic>? query,
  }) async {
    return _handle(
      () => _http
          .post(
            _uri(path, query, formal),
            headers: _headers(json: true),
            body: jsonEncode(body),
          )
          .timeout(_timeout),
    );
  }

  /// multipart 表单，bbs-go 的登录/点赞等接口用这个。
  Future<dynamic> postForm(String path, Map<String, dynamic> fields) async {
    return _handle(() async {
      final request = http.MultipartRequest('POST', _uri(path));
      request.headers.addAll(_headers());
      fields.forEach((key, value) {
        if (value == null) return;
        request.fields[key] = value.toString();
      });
      final streamed = await _http.send(request).timeout(_timeout);
      return http.Response.fromStream(streamed);
    });
  }

  /// multipart 文件上传，bbs-go 的 `/api/upload` 用这个。
  ///
  /// 字段名必须是 [field]，bbs-go 的 UploadHandle 固定读
  /// `ctx.Request.FormFile("image")`，换个名字服务端拿不到文件。
  Future<dynamic> uploadFile(
    String path,
    String field,
    String filePath, {
    Map<String, dynamic> fields = const {},
  }) async {
    return _handle(() async {
      final request = http.MultipartRequest('POST', _uri(path));
      request.headers.addAll(_headers());
      fields.forEach((key, value) {
        if (value == null) return;
        request.fields[key] = value.toString();
      });
      request.files.add(await http.MultipartFile.fromPath(field, filePath));
      // 上传比普通请求慢，单独放宽超时
      final streamed = await _http.send(request).timeout(_uploadTimeout);
      return http.Response.fromStream(streamed);
    });
  }

  Future<dynamic> _handle(Future<http.Response> Function() send) async {
    http.Response response;
    try {
      response = await send();
    } on TimeoutException {
      throw NetworkException('网络连接超时，请稍后重试');
    } on SocketException {
      throw NetworkException();
    } on http.ClientException {
      throw NetworkException();
    } catch (error) {
      if (error is ApiException) rethrow;
      throw NetworkException();
    }

    String text;
    try {
      text = utf8.decode(response.bodyBytes);
    } catch (_) {
      text = response.body;
    }

    dynamic decoded;
    if (text.isNotEmpty) {
      try {
        decoded = jsonDecode(text);
      } catch (_) {
        decoded = null;
      }
    }

    if (decoded is! Map<String, dynamic>) {
      if (response.statusCode >= 200 && response.statusCode < 300) {
        throw ApiException('接口返回内容无法解析', status: response.statusCode);
      }
      throw ApiException(
        '请求失败 (HTTP ${response.statusCode})',
        status: response.statusCode,
      );
    }

    final success = decoded['success'];
    final errorCode = _toInt(decoded['errorCode']);
    final failed =
        success == false ||
        (success == null && errorCode != null && errorCode != 0);

    if (failed) {
      final message = (decoded['message'] ?? '').toString();
      if (errorCode == 1) {
        await TokenStore.clear();
        onUnauthorized?.call();
      }
      if (errorCode == 40301) {
        onTestAccessDenied?.call();
      }
      throw ApiException(
        message.isEmpty ? '请求失败' : message,
        status: response.statusCode,
        code: errorCode,
      );
    }

    return decoded['data'];
  }

  static int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }
}

/// 分页信封 { cursor, hasMore, results }。
class PageResult<T> {
  PageResult({
    required this.items,
    required this.cursor,
    required this.hasMore,
  });

  final List<T> items;
  final String cursor;
  final bool hasMore;

  static PageResult<T> fromJson<T>(
    dynamic json,
    T Function(Map<String, dynamic>) parse,
  ) {
    if (json is! Map) {
      return PageResult<T>(items: const [], cursor: '', hasMore: false);
    }
    final list = json['results'];
    final items = <T>[];
    if (list is List) {
      for (final item in list) {
        if (item is Map<String, dynamic>) items.add(parse(item));
      }
    }
    return PageResult<T>(
      items: items,
      cursor: (json['cursor'] ?? '').toString(),
      hasMore: json['hasMore'] == true,
    );
  }
}
