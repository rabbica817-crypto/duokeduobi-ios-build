/// 接口错误：message 直接来自后端信封的 message 字段，可直接展示给用户。
class ApiException implements Exception {
  ApiException(this.message, {this.status = 0, this.code});

  final String message;
  final int status;

  /// 后端 errorCode，1 表示未登录 / token 失效。
  final int? code;

  bool get unauthorized => code == 1;

  @override
  String toString() => message;
}

/// 网络层失败（断网、超时、DNS 等），与业务错误分开，便于统一文案。
class NetworkException extends ApiException {
  NetworkException([super.message = '网络连接失败，请检查网络后重试']);
}
