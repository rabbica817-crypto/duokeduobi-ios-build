import 'package:flutter/foundation.dart';

import '../api/client.dart';
import '../api/endpoints.dart';
import '../api/token_store.dart';
import '../models/user.dart';

/// 全局登录态。轻量场景用 ChangeNotifier 足够，不引入状态管理框架。
class Session extends ChangeNotifier {
  Session._();

  static final Session instance = Session._();

  User? _user;
  bool _ready = false;

  User? get user => _user;

  bool get isLoggedIn => _user != null;

  bool get ready => _ready;

  Future<void> init() async {
    ApiClient.onUnauthorized = _handleUnauthorized;
    await TokenStore.load();
    if (!TokenStore.hasToken) {
      _ready = true;
      notifyListeners();
      return;
    }
    try {
      _user = await ForumApi.currentUser();
      if (_user == null) await TokenStore.clear();
    } catch (_) {
      _user = null;
    } finally {
      _ready = true;
      notifyListeners();
    }
  }

  void _handleUnauthorized() {
    if (_user == null) return;
    _user = null;
    notifyListeners();
  }

  Future<User> signIn({
    required String username,
    required String password,
    required String captchaId,
    required String captchaCode,
  }) async {
    // 登录请求自身的 401 由登录页提示具体原因，不触发全局「登录已过期」。
    ApiClient.beginAuthRequest();
    try {
      final result = await ForumApi.signIn(
        username: username,
        password: password,
        captchaId: captchaId,
        captchaCode: captchaCode,
      );
      await TokenStore.save(result.token);
      var user = result.user;
      if (user == null) {
        try {
          user = await ForumApi.currentUser();
        } catch (_) {
          user = null;
        }
      }
      _user = user;
      _ready = true;
      notifyListeners();
      if (user == null) {
        throw StateError('登录成功但未取到用户信息');
      }
      return user;
    } finally {
      ApiClient.endAuthRequest();
    }
  }

  /// 注册。成功后 bbs-go 直接返回 token，所以这里和 signIn 一样
  /// 保存 token、拉一次用户信息、通知界面刷新——不需要用户再登录一次。
  Future<User> signUp({
    required String username,
    required String nickname,
    required String email,
    required String password,
    required String rePassword,
    required String captchaId,
    required String captchaCode,
  }) async {
    // 注册请求自身的 401 由注册 / 登录页提示，不触发全局「登录已过期」。
    ApiClient.beginAuthRequest();
    try {
      final result = await ForumApi.signUp(
        username: username,
        nickname: nickname,
        email: email,
        password: password,
        rePassword: rePassword,
        captchaId: captchaId,
        captchaCode: captchaCode,
      );
      await TokenStore.save(result.token);
      var user = result.user;
      if (user == null) {
        try {
          user = await ForumApi.currentUser();
        } catch (_) {
          user = null;
        }
      }
      _user = user;
      _ready = true;
      notifyListeners();
      if (user == null) {
        throw StateError('注册成功但未取到用户信息');
      }
      return user;
    } finally {
      ApiClient.endAuthRequest();
    }
  }

  Future<void> refreshUser() async {
    if (!TokenStore.hasToken) {      _user = null;
      notifyListeners();
      return;
    }
    try {
      _user = await ForumApi.currentUser();
      if (_user == null) await TokenStore.clear();
    } catch (_) {
      // 网络异常时保留旧用户，避免一次抖动就把界面踢成未登录
    }
    notifyListeners();
  }

  Future<void> signOut() async {
    await TokenStore.clear();
    _user = null;
    notifyListeners();
  }
}
