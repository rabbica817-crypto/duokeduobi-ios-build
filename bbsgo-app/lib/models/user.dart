import 'json.dart';

class User {
  const User({
    required this.id,
    this.idEncode = '',
    required this.username,
    required this.nickname,
    required this.avatar,
    required this.description,
    required this.level,
    required this.levelTitle,
    required this.exp,
    required this.score,
    required this.topicCount,
    required this.fansCount,
    required this.commentCount,
    required this.createTime,
    required this.roles,
    required this.expProgressPercent,
    required this.expNeedForNextLevel,
    required this.isMaxLevel,
  });

  final String id;
  final String idEncode;
  final String username;
  final String nickname;
  final String avatar;
  final String description;
  final int level;
  final String levelTitle;
  final int exp;
  final int score;
  final int topicCount;
  final int fansCount;
  final int commentCount;
  final int createTime;
  final List<String> roles;

  /// bbs-go 自带的等级进度（商城接口不可用时的兜底展示）
  final int expProgressPercent;
  final int expNeedForNextLevel;
  final bool isMaxLevel;

  String get displayName {
    if (nickname.trim().isNotEmpty) return nickname;
    if (username.trim().isNotEmpty) return username;
    return '匿名';
  }

  bool get isStaff {
    for (final role in roles) {
      final value = role.toLowerCase();
      if (value == 'owner' ||
          value == 'admin' ||
          value == 'administrator' ||
          value.contains('站长') ||
          value.contains('管理员')) {
        return true;
      }
    }
    return false;
  }

  factory User.fromJson(Map<String, dynamic> json) {
    final progress = json['expProgress'];
    final progressMap = progress is Map<String, dynamic>
        ? progress
        : const <String, dynamic>{};
    return User(
      id: jString(json['id']),
      idEncode: jString(json['idEncode']).isEmpty
          ? jString(json['id'])
          : jString(json['idEncode']),
      username: jString(json['username']),
      nickname: jString(json['nickname']),
      avatar: jString(json['avatar']),
      description: jString(json['description']),
      level: jInt(json['level']),
      levelTitle: jString(json['levelTitle']),
      exp: jInt(json['exp']),
      score: jInt(json['score']),
      topicCount: jInt(json['topicCount']),
      fansCount: jInt(json['fansCount']),
      commentCount: jInt(json['commentCount']),
      createTime: jInt(json['createTime']),
      roles: jStringList(json['roles']),
      expProgressPercent: jInt(progressMap['expProgressPercent']),
      expNeedForNextLevel: jInt(progressMap['expNeedForNextLevel']),
      isMaxLevel: jBool(progressMap['isMaxLevel']),
    );
  }
}

class LoginResult {
  const LoginResult({required this.token, required this.user});

  final String token;
  final User? user;

  factory LoginResult.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    return LoginResult(
      token: jString(json['token']),
      user: rawUser is Map<String, dynamic> ? User.fromJson(rawUser) : null,
    );
  }
}
