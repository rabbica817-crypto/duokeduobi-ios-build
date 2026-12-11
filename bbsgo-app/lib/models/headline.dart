import 'json.dart';
import 'topic.dart';

/// 一条帖子的头条上榜信息。字段和 headline.mjs 的 feedItem 对齐。
class HeadlineMeta {
  const HeadlineMeta({
    required this.likes60,
    required this.views5,
    required this.heat,
    required this.leftSec,
    required this.expireAt,
    required this.renewCount,
    required this.manual,
    required this.longForm,
  });

  /// 最近 60 分钟「首次有效点赞」人数
  final int likes60;

  /// 最近 5 分钟去重浏览人数
  final int views5;

  /// 热度 = likes60 × 3 + views5
  final int heat;

  /// 还有多少秒下榜
  final int leftSec;

  final int expireAt;
  final int renewCount;
  final bool manual;

  /// 长文自动上榜：保留 72 小时，不参与热度续期
  final bool longForm;

  factory HeadlineMeta.fromJson(Map<String, dynamic> json) {
    return HeadlineMeta(
      likes60: jInt(json['likes60']),
      views5: jInt(json['views5']),
      heat: jInt(json['heat']),
      leftSec: jInt(json['leftSec']),
      expireAt: jInt(json['expireAt']),
      renewCount: jInt(json['renewCount']),
      manual: jBool(json['manual']),
      longForm: jBool(json['longForm']),
    );
  }
}

/// 头条榜里的一条：帖子本体 + 上榜信息。
class HeadlineItem {
  const HeadlineItem({required this.topic, required this.meta});

  final Topic topic;
  final HeadlineMeta meta;

  factory HeadlineItem.fromJson(Map<String, dynamic> json) {
    return HeadlineItem(
      topic: Topic.fromJson(json),
      meta: HeadlineMeta.fromJson(jMap(json['headline'])),
    );
  }
}

/// 服务端的头条规则（后台可改，这里只用来在页面上写一句说明）。
class HeadlineRules {
  const HeadlineRules({
    required this.enabled,
    required this.likeThreshold,
    required this.likeWindowMin,
    required this.viewThreshold,
    required this.viewWindowMin,
    required this.holdMin,
    required this.maxSize,
    required this.rewardPoints,
  });

  final bool enabled;
  final int likeThreshold;
  final int likeWindowMin;
  final int viewThreshold;
  final int viewWindowMin;
  final int holdMin;
  final int maxSize;
  final int rewardPoints;

  static const empty = HeadlineRules(
    enabled: true,
    likeThreshold: 10,
    likeWindowMin: 60,
    viewThreshold: 10,
    viewWindowMin: 5,
    holdMin: 20,
    maxSize: 20,
    rewardPoints: 10,
  );

  factory HeadlineRules.fromJson(Map<String, dynamic> json) {
    if (json.isEmpty) return empty;
    return HeadlineRules(
      enabled: jBool(json['enabled']),
      likeThreshold: jInt(json['likeThreshold']) == 0 ? 10 : jInt(json['likeThreshold']),
      likeWindowMin: jInt(json['likeWindowMin']) == 0 ? 60 : jInt(json['likeWindowMin']),
      viewThreshold: jInt(json['viewThreshold']) == 0 ? 10 : jInt(json['viewThreshold']),
      viewWindowMin: jInt(json['viewWindowMin']) == 0 ? 5 : jInt(json['viewWindowMin']),
      holdMin: jInt(json['holdMin']) == 0 ? 20 : jInt(json['holdMin']),
      maxSize: jInt(json['maxSize']) == 0 ? 20 : jInt(json['maxSize']),
      rewardPoints: jInt(json['rewardPoints']),
    );
  }
}

class HeadlineFeed {
  const HeadlineFeed({required this.items, required this.rules});

  final List<HeadlineItem> items;
  final HeadlineRules rules;

  factory HeadlineFeed.fromJson(Map<String, dynamic> json) {
    return HeadlineFeed(
      items: jList(json['items'])
          .whereType<Map<String, dynamic>>()
          .map(HeadlineItem.fromJson)
          .toList(),
      rules: HeadlineRules.fromJson(jMap(json['rules'])),
    );
  }
}

/// 点赞 / 浏览接口回来的统计。
class HeadlineStat {
  const HeadlineStat({
    required this.liked,
    required this.likes60,
    required this.views5,
    required this.onBoard,
    required this.expireAt,
  });

  final bool liked;
  final int likes60;
  final int views5;
  final bool onBoard;
  final int expireAt;

  factory HeadlineStat.fromJson(Map<String, dynamic> json) {
    return HeadlineStat(
      liked: jBool(json['liked']),
      likes60: jInt(json['likes60']),
      views5: jInt(json['views5']),
      onBoard: jBool(json['onBoard']),
      expireAt: jInt(json['expireAt']),
    );
  }
}
