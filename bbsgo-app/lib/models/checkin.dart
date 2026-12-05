import 'json.dart';

class CheckinDetail {
  const CheckinDetail({
    required this.gainedBase,
    required this.pctPoints,
    required this.cards,
    required this.rate,
    required this.double,
    required this.streak,
  });

  final int gainedBase;
  final int pctPoints;
  final int cards;
  final String rate;
  final bool double;
  final int streak;

  factory CheckinDetail.fromJson(Map<String, dynamic> json) {
    return CheckinDetail(
      gainedBase: jInt(json['gainedBase']),
      pctPoints: jInt(json['pctPoints']),
      cards: jInt(json['cards']),
      rate: jString(json['rate']),
      double: jBool(json['double']),
      streak: jInt(json['streak']),
    );
  }
}

/// 补签卡状态。和商城钱包同源：卡数、本月已用、月上限、能补哪天。
class CheckinMakeup {
  const CheckinMakeup({
    required this.cards,
    required this.used,
    required this.limit,
    required this.gapDay,
    required this.canUse,
  });

  final int cards;
  final int used;
  final int limit;
  final String gapDay;
  final bool canUse;

  factory CheckinMakeup.fromJson(Map<String, dynamic> json) {
    return CheckinMakeup(
      cards: jInt(json['cards']),
      used: jInt(json['used']),
      limit: jInt(json['limit'], 2),
      gapDay: jString(json['gapDay']),
      canUse: jBool(json['canUse']),
    );
  }
}

/// 连签里程碑：每满 7/15/30 天的奖励参数（比例和上限由管理员配置）。
class CheckinMilestones {
  const CheckinMilestones({
    required this.every7Pct,
    required this.every15Cards,
    required this.every30Pct,
    required this.cap30,
  });

  final double every7Pct;
  final int every15Cards;
  final double every30Pct;
  final int cap30;

  factory CheckinMilestones.fromJson(Map<String, dynamic> json) {
    return CheckinMilestones(
      every7Pct: jDouble(json['every7']),
      every15Cards: jInt(json['every15']),
      every30Pct: jDouble(json['every30']),
      cap30: jInt(json['cap30'], 500),
    );
  }
}

/// 每日签到状态（/activity-api/checkin 的 GET 与 POST 都回这份）。
///
/// 字段和 bbsgo-web/activity.mjs 的 checkinPayload 对齐；
/// POST 签到时会额外带 detail / gained，GET 时为空。
class CheckinState {
  const CheckinState({
    required this.signedToday,
    required this.streak,
    required this.points,
    required this.doubleActive,
    required this.total,
    required this.gained,
    required this.detail,
    required this.firstToday,
    required this.lastDate,
    required this.days,
    required this.todayCount,
    required this.participants,
    required this.broken,
    required this.makeup,
    required this.milestones,
  });

  final bool signedToday;
  final int streak;

  /// 基础签到分（首签双倍时页面显示 ×2）
  final int points;
  final bool doubleActive;
  final int total;
  final int gained;
  final CheckinDetail? detail;

  /// 今天还没人签到 —— 现在签就是双倍
  final bool firstToday;
  final String lastDate;

  /// 最近 90 天的签到日期（YYYY-MM-DD），签到日历用
  final List<String> days;
  final int todayCount;
  final int participants;

  /// 断签判定（最后一次签到早于昨天）
  final bool broken;
  final CheckinMakeup makeup;
  final CheckinMilestones milestones;

  factory CheckinState.fromJson(Map<String, dynamic> json) {
    final rawDetail = json['detail'];
    final rawDays = json['days'];
    return CheckinState(
      signedToday: jBool(json['signedToday']),
      streak: jInt(json['streak']),
      points: jInt(json['points'], 100),
      doubleActive: jBool(json['doubleActive']),
      total: jInt(json['total']),
      gained: jInt(json['gained']),
      detail: rawDetail is Map<String, dynamic>
          ? CheckinDetail.fromJson(rawDetail)
          : null,
      firstToday: jBool(json['firstToday']),
      lastDate: jString(json['lastDate']),
      days: rawDays is List
          ? rawDays.whereType<String>().toList(growable: false)
          : const [],
      todayCount: jInt(json['todayCount']),
      participants: jInt(json['participants']),
      broken: jBool(json['broken']),
      makeup: json['makeup'] is Map<String, dynamic>
          ? CheckinMakeup.fromJson(json['makeup'] as Map<String, dynamic>)
          : const CheckinMakeup(
              cards: 0,
              used: 0,
              limit: 2,
              gapDay: '',
              canUse: false,
            ),
      milestones: json['milestones'] is Map<String, dynamic>
          ? CheckinMilestones.fromJson(json['milestones'] as Map<String, dynamic>)
          : const CheckinMilestones(
              every7Pct: 0,
              every15Cards: 0,
              every30Pct: 0,
              cap30: 500,
            ),
    );
  }
}
