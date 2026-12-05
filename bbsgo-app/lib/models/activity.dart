import 'checkin.dart';
import 'json.dart';

/// 一个活动（/activity-api/bootstrap 的 activities 数组元素）。
///
/// 字段与 bbsgo-web/activity.mjs 的 publicActivity 对齐。
/// kind 取值：checkin（每日签到）/ submit（投稿征集）/ survey（问卷）/ html（网页活动）。
class ActivityInfo {
  const ActivityInfo({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.emoji,
    required this.desc,
    required this.rules,
    required this.cover,
    required this.checkinPoints,
    required this.state,
    required this.open,
    required this.startTime,
    required this.endTime,
    this.questions = const [],
    this.allowRepeat = false,
    this.visibleUserIds = const [],
    this.visibleRoles = const [],
  });

  final String id;
  final String kind;
  final String title;
  final String subtitle;
  final String emoji;
  final String desc;
  final List<String> rules;
  final String cover;
  final int checkinPoints;
  final String state;
  final bool open;
  final int startTime;
  final int endTime;

  /// 问卷题目（仅 kind == survey 时有内容）。
  final List<SurveyQuestion> questions;

  /// 问卷是否允许重复提交（默认每人一次）。
  final bool allowRepeat;

  /// 可见用户白名单；为空表示不限制具体用户。
  final List<String> visibleUserIds;

  /// 可见角色白名单；为空表示不限制角色。
  final List<String> visibleRoles;

  bool get isCheckin => kind == 'checkin';
  bool get isSurvey => kind == 'survey';

  /// 客户端当前能直接参与的只有签到；投稿/问卷/网页活动都回网页版。
  bool get supportedInApp => kind == 'checkin';

  String get kindLabel {
    switch (kind) {
      case 'checkin':
        return '签到';
      case 'submit':
        return '投稿';
      case 'survey':
        return '问卷';
      case 'html':
        return '网页活动';
      default:
        return '活动';
    }
  }

  factory ActivityInfo.fromJson(Map<String, dynamic> json) {
    return ActivityInfo(
      id: jString(json['id']),
      kind: jString(json['kind']),
      title: jString(json['title']),
      subtitle: jString(json['subtitle']),
      emoji: jString(json['emoji']),
      desc: jString(json['desc']),
      rules: jStringList(json['rules']),
      cover: jString(json['cover']),
      checkinPoints: jInt(json['checkinPoints'], 100),
      state: jString(json['state']),
      open: jBool(json['open']),
      startTime: jInt(json['startTime']),
      endTime: jInt(json['endTime']),
      questions: jList(json['questions'])
          .whereType<Map<String, dynamic>>()
          .map(SurveyQuestion.fromJson)
          .toList(),
      allowRepeat: jBool(json['allowRepeat']),
      visibleUserIds: jStringList(json['visibleUserIds']),
      visibleRoles: jStringList(json['visibleRoles']),
    );
  }
}

/// 题目的显示条件（showIf）。
///
/// 依赖题一定是当前题之前的题；values 是选项文本（评分题为 "1".."5"）。
/// op 取值：
///   - eq / ne：按字符串比较（单选、评分）
///   - in / notIn：答案集合与 values 相交 / 不相交（多选）
class SurveyShowIf {
  const SurveyShowIf({
    required this.questionId,
    required this.op,
    required this.values,
  });

  final String questionId;
  final String op;
  final List<String> values;

  bool get isValid =>
      questionId.isNotEmpty && op.isNotEmpty && values.isNotEmpty;

  /// 字段缺失或结构不对时返回 null，避免脏数据把题目永久隐藏。
  static SurveyShowIf? fromJsonOrNull(dynamic raw) {
    if (raw is! Map) return null;
    final json = jMap(raw);
    final showIf = SurveyShowIf(
      questionId: jString(json['questionId']).trim(),
      op: jString(json['op']).trim(),
      values: jStringList(json['values']),
    );
    return showIf.isValid ? showIf : null;
  }
}

/// 问卷的一道题。type: single（单选）/ multi（多选）/ text（填空）/ rating（评分 1..5）。
class SurveyQuestion {
  const SurveyQuestion({
    required this.id,
    required this.type,
    required this.title,
    required this.options,
    required this.required,
    required this.maxSelect,
    required this.placeholder,
    this.showIf,
  });

  final String id;
  final String type;
  final String title;
  final List<String> options;
  final bool required;
  final int maxSelect;
  final String placeholder;

  /// 可见条件；null 表示始终显示。
  final SurveyShowIf? showIf;

  bool get isMulti => type == 'multi';
  bool get isText => type == 'text';

  /// 评分题：1..5 分，无选项。
  bool get isRating => type == 'rating';

  factory SurveyQuestion.fromJson(Map<String, dynamic> json) => SurveyQuestion(
        id: jString(json['id']),
        type: jString(json['type']).isEmpty ? 'single' : jString(json['type']),
        title: jString(json['title']),
        options: jStringList(json['options']),
        required: jBool(json['required']),
        maxSelect: jInt(json['maxSelect'], 1),
        placeholder: jString(json['placeholder']),
        showIf: SurveyShowIf.fromJsonOrNull(json['showIf']),
      );
}

/// 首页横幅（网络托管）。图片是 /activity-api/file/xxx，展示时走 serviceMedia。
///
/// 点击目标由服务端下发的 target 决定：
///   - type: survey（问卷）/ activity（活动大厅）/ topic（帖子）/ url（外链）
///   - 老数据没有 target 时，回退把 linkUrl 当作外链。
class HomeBanner {
  const HomeBanner({
    required this.id,
    required this.image,
    required this.title,
    required this.linkUrl,
    required this.order,
    this.targetType = '',
    this.targetId = '',
    this.targetUrl = '',
  });

  final String id;
  final String image;
  final String title;
  final String linkUrl;
  final int order;

  /// 跳转类型：survey / activity / topic / url / ''（不跳转）。
  final String targetType;

  /// survey 为活动 id，topic 为帖子 id；其它类型一般为空。
  final String targetId;

  /// url 类型的目标地址（相对路径由调用方补全域名）。
  final String targetUrl;

  factory HomeBanner.fromJson(Map<String, dynamic> json) {
    final rawTarget = json['target'];
    var targetType = '';
    var targetId = '';
    var targetUrl = '';
    if (rawTarget is Map) {
      final target = jMap(rawTarget);
      targetType = jString(target['type']).trim();
      targetId = jString(target['id']).trim();
      targetUrl = jString(target['url']).trim();
    }
    final linkUrl = jString(json['linkUrl']).trim();
    // 老数据兼容：没有结构化 target，但有外链就按 url 处理。
    if (targetType.isEmpty && linkUrl.isNotEmpty) {
      targetType = 'url';
      targetUrl = linkUrl;
    }
    // 声明了 url 但 url 字段为空时，继续用 linkUrl 兜底。
    if (targetType == 'url' && targetUrl.isEmpty) {
      targetUrl = linkUrl;
    }
    return HomeBanner(
      id: jString(json['id']),
      image: jString(json['image']),
      title: jString(json['title']),
      linkUrl: linkUrl,
      order: jInt(json['order']),
      targetType: targetType,
      targetId: targetId,
      targetUrl: targetUrl,
    );
  }
}

/// 活动大厅启动数据（/activity-api/bootstrap）。
class ActivityBootstrap {
  const ActivityBootstrap({
    required this.activities,
    required this.checkin,
    this.submittedSurveys = const [],
  });

  final List<ActivityInfo> activities;
  final CheckinState checkin;

  /// 我已提交过的问卷 activityId，用来把卡片标成「已提交」。
  final List<String> submittedSurveys;

  factory ActivityBootstrap.fromJson(Map<String, dynamic> json) {
    final rawActivities = json['activities'];
    final rawCheckin = json['checkin'];
    return ActivityBootstrap(
      activities: jList(rawActivities)
          .whereType<Map<String, dynamic>>()
          .map(ActivityInfo.fromJson)
          .toList(),
      submittedSurveys: jStringList(json['surveys']),
      checkin: rawCheckin is Map<String, dynamic>
          ? CheckinState.fromJson(rawCheckin)
          : const CheckinState(
              signedToday: false,
              streak: 0,
              points: 100,
              doubleActive: false,
              total: 0,
              gained: 0,
              detail: null,
              firstToday: false,
              lastDate: '',
              days: [],
              todayCount: 0,
              participants: 0,
              broken: false,
              makeup: CheckinMakeup(
                cards: 0,
                used: 0,
                limit: 2,
                gapDay: '',
                canUse: false,
              ),
              milestones: CheckinMilestones(
                every7Pct: 0,
                every15Cards: 0,
                every30Pct: 0,
                cap30: 500,
              ),
            ),
    );
  }
}
