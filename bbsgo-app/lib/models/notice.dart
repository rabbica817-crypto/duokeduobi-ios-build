import 'json.dart';

/// 众测通知（/beta-api/notices 返回的一条）。
///
/// 服务端结构：{ id, userId, itemId, title, content, read, time }
class BetaNotice {
  const BetaNotice({
    required this.id,
    required this.itemId,
    required this.title,
    required this.content,
    required this.read,
    required this.time,
  });

  final String id;
  final String itemId;
  final String title;
  final String content;
  final bool read;
  final int time;

  factory BetaNotice.fromJson(Map<String, dynamic> json) {
    return BetaNotice(
      id: jString(json['id']),
      itemId: jString(json['itemId']),
      title: jString(json['title']),
      content: jString(json['content']),
      read: jBool(json['read']),
      time: jInt(json['time']),
    );
  }
}

/// 通知列表 + 未读数
class BetaNoticeFeed {
  const BetaNoticeFeed({required this.items, required this.unread});

  final List<BetaNotice> items;
  final int unread;

  factory BetaNoticeFeed.fromJson(Map<String, dynamic> json) {
    final raw = json['results'];
    final items = raw is List
        ? raw
            .whereType<Map<String, dynamic>>()
            .map(BetaNotice.fromJson)
            .toList()
        : <BetaNotice>[];
    return BetaNoticeFeed(items: items, unread: jInt(json['unread']));
  }
}
