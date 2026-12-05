import 'json.dart';

/// 好友 / IM 相关模型。
///
/// 对应 bbsgo-web/friend.mjs 的返回结构。所有 id 都是 bbs-go 的 idEncode
/// 加密串（和论坛帖子、用户 id 同一套），不要当 int 用。

/// 用户资料快照（好友、申请、会话对方都用它）。
class FriendProfile {
  const FriendProfile({
    required this.userId,
    required this.nickname,
    required this.avatar,
  });

  final String userId;
  final String nickname;
  final String avatar;

  String get displayName => nickname.isNotEmpty ? nickname : userId;

  factory FriendProfile.fromJson(Map<String, dynamic> json) {
    return FriendProfile(
      userId: jString(json['userId']),
      nickname: jString(json['nickname']),
      avatar: jString(json['avatar']),
    );
  }
}

/// 好友申请。status: pending / accepted / rejected
class FriendRequest {
  const FriendRequest({
    required this.id,
    required this.from,
    required this.to,
    required this.message,
    required this.status,
    required this.createTime,
  });

  final String id;
  final FriendProfile from;
  final FriendProfile to;
  final String message;
  final String status;
  final int createTime;

  bool get pending => status == 'pending';

  factory FriendRequest.fromJson(Map<String, dynamic> json) {
    return FriendRequest(
      id: jString(json['id']),
      from: FriendProfile.fromJson(jMap(json['from'])),
      to: FriendProfile.fromJson(jMap(json['to'])),
      message: jString(json['message']),
      status: jString(json['status']),
      createTime: jInt(json['createTime']),
    );
  }
}

/// 好友（带建立时间）。
class FriendEntry {
  const FriendEntry({required this.profile, required this.createTime});

  final FriendProfile profile;
  final int createTime;

  factory FriendEntry.fromJson(Map<String, dynamic> json) {
    return FriendEntry(
      profile: FriendProfile.fromJson(json),
      createTime: jInt(json['createTime']),
    );
  }
}

/// 会话摘要（列表用，不含消息正文）。
class FriendThread {
  const FriendThread({
    required this.id,
    required this.peer,
    required this.lastTime,
    required this.lastText,
    required this.lastFrom,
    required this.unread,
  });

  final String id;
  final FriendProfile peer;
  final int lastTime;
  final String lastText;
  final String lastFrom;
  final int unread;

  factory FriendThread.fromJson(Map<String, dynamic> json) {
    return FriendThread(
      id: jString(json['id']),
      peer: FriendProfile.fromJson(jMap(json['peer'])),
      lastTime: jInt(json['lastTime']),
      lastText: jString(json['lastText']),
      lastFrom: jString(json['lastFrom']),
      unread: jInt(json['unread']),
    );
  }
}

/// 一条私信。
class FriendMessage {
  const FriendMessage({
    required this.id,
    required this.threadId,
    required this.from,
    required this.to,
    required this.text,
    required this.createTime,
    required this.read,
    this.serverMine,
  });

  final String id;
  final String threadId;
  final String from;
  final String to;
  final String text;
  final int createTime;
  final bool read;

  /// 服务端算好的「这条是不是我发的」。
  ///
  /// 为什么要服务端给：`from` 存的是 idEncode（bbs-go 对外的加密 id，
  /// 例如 ua），而客户端手里的 `user.id` 是数字（例如 1）。
  /// 原来写 `from == myUserId` 永远不相等，导致自己发的消息全被
  /// 显示成对方发的——气泡跑到左边、还顶着对方头像。
  final bool? serverMine;

  /// 是不是我发的（决定气泡靠左还是靠右）。
  ///
  /// 优先用服务端的判断；老服务端没这个字段时退回比较 from。
  bool mine(String myUserId) {
    if (serverMine != null) return serverMine!;
    return from == myUserId;
  }

  factory FriendMessage.fromJson(Map<String, dynamic> json) {
    return FriendMessage(
      id: jString(json['id']),
      threadId: jString(json['threadId']),
      from: jString(json['from']),
      to: jString(json['to']),
      text: jString(json['text']),
      createTime: jInt(json['createTime']),
      read: jBool(json['read']),
      serverMine: json['mine'] is bool ? json['mine'] as bool : null,
    );
  }
}

/// 世界频道消息（测试服公共聊天）。
class WorldMessage {
  const WorldMessage({
    required this.id,
    required this.userId,
    required this.nickname,
    required this.avatar,
    required this.text,
    required this.createTime,
    required this.mine,
  });

  final String id;
  final String userId;
  final String nickname;
  final String avatar;
  final String text;
  final int createTime;

  /// 服务端算好的「是不是我发的」。
  final bool mine;

  String get displayName => nickname.isEmpty ? '用户' : nickname;

  factory WorldMessage.fromJson(Map<String, dynamic> json) {
    return WorldMessage(
      id: jString(json['id']),
      userId: jString(json['userId']),
      nickname: jString(json['nickname']),
      avatar: jString(json['avatar']),
      text: jString(json['text']),
      createTime: jInt(json['createTime']),
      mine: jBool(json['mine']),
    );
  }
}

/// `/friend-api/bootstrap` 的整体快照。
class FriendBootstrap {
  const FriendBootstrap({
    required this.enabled,
    required this.meId,
    required this.friends,
    required this.requests,
    required this.outgoing,
    required this.threads,
    required this.unread,
  });

  final bool enabled;
  final String meId;
  final List<FriendEntry> friends;
  final List<FriendRequest> requests;
  final List<FriendRequest> outgoing;
  final List<FriendThread> threads;
  final int unread;

  static const FriendBootstrap empty = FriendBootstrap(
    enabled: false,
    meId: '',
    friends: [],
    requests: [],
    outgoing: [],
    threads: [],
    unread: 0,
  );

  factory FriendBootstrap.fromJson(Map<String, dynamic> json) {
    final me = jMap(json['me']);
    return FriendBootstrap(
      enabled: jBool(json['enabled']),
      meId: jString(me['userId']),
      friends: jList(json['friends'])
          .whereType<Map<String, dynamic>>()
          .map(FriendEntry.fromJson)
          .toList(),
      requests: jList(json['requests'])
          .whereType<Map<String, dynamic>>()
          .map(FriendRequest.fromJson)
          .toList(),
      outgoing: jList(json['outgoing'])
          .whereType<Map<String, dynamic>>()
          .map(FriendRequest.fromJson)
          .toList(),
      threads: jList(json['threads'])
          .whereType<Map<String, dynamic>>()
          .map(FriendThread.fromJson)
          .toList(),
      unread: jInt(json['unread']),
    );
  }
}
