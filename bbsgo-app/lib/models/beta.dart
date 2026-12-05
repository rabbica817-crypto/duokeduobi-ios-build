import 'json.dart';

/// 众测反馈的阶段 / 定级，字段与 bbsgo-web/beta.mjs 的 STAGES / LEVELS 对齐。
class BetaStage {
  const BetaStage({required this.key, required this.name, required this.emoji});

  final String key;
  final String name;
  final String emoji;

  factory BetaStage.fromJson(Map<String, dynamic> json) => BetaStage(
        key: jString(json['key']),
        name: jString(json['name']),
        emoji: jString(json['emoji']),
      );
}

class BetaLevel {
  const BetaLevel({
    required this.key,
    required this.name,
    required this.emoji,
    required this.color,
    required this.points,
    this.desc = '',
  });

  final String key;
  final String name;
  final String emoji;
  final String color;
  final int points;

  /// 这一档的说明，例如「功能完全不可用，没有绕过办法」。
  /// 服务端一直有下发，但模型之前没接——管理员定级时看不到判断依据。
  final String desc;

  factory BetaLevel.fromJson(Map<String, dynamic> json) => BetaLevel(
        key: jString(json['key']),
        name: jString(json['name']),
        emoji: jString(json['emoji']),
        color: jString(json['color']),
        points: jInt(json['points']),
        desc: jString(json['desc']),
      );
}

/// 阶段 / 定级映射表（服务端 bootstrap 下发，本地不写死中文名）。
class BetaMeta {
  const BetaMeta({required this.stages, required this.levels});

  final List<BetaStage> stages;
  final List<BetaLevel> levels;

  static const BetaMeta empty = BetaMeta(stages: [], levels: []);

  BetaStage stageOf(String key) => stages.firstWhere(
        (s) => s.key == key,
        orElse: () => BetaStage(key: key, name: key, emoji: ''),
      );

  BetaLevel? levelOf(String? key) {
    if (key == null || key.isEmpty) return null;
    for (final l in levels) {
      if (l.key == key) return l;
    }
    return null;
  }

  factory BetaMeta.fromJson(Map<String, dynamic> json) {
    return BetaMeta(
      stages: jList(json['stages'])
          .whereType<Map<String, dynamic>>()
          .map(BetaStage.fromJson)
          .toList(),
      levels: jList(json['levels'])
          .whereType<Map<String, dynamic>>()
          .map(BetaLevel.fromJson)
          .toList(),
    );
  }
}

class BetaStats {
  const BetaStats({
    required this.total,
    required this.open,
    required this.done,
    required this.mine,
    required this.unread,
  });

  final int total;
  final int open;
  final int done;
  final int mine;
  final int unread;

  factory BetaStats.fromJson(Map<String, dynamic> json) => BetaStats(
        total: jInt(json['total']),
        open: jInt(json['open']),
        done: jInt(json['done']),
        mine: jInt(json['mine']),
        unread: jInt(json['unread']),
      );
}

/// 众测项目。默认「众测一般项目」所有人可见；私有项目只有成员 + 管理员可见。
class BetaProject {
  const BetaProject({
    required this.id,
    required this.name,
    this.desc = '',
    this.visibility = 'public',
    this.isDefault = false,
    this.memberCount = 0,
    this.itemCount = 0,
    this.joined = false,
  });

  final String id;
  final String name;
  final String desc;

  /// public / private
  final String visibility;
  final bool isDefault;
  final int memberCount;
  final int itemCount;

  /// 当前用户是否在项目内（管理员恒为 true）
  final bool joined;

  bool get isPrivate => visibility == 'private';

  factory BetaProject.fromJson(Map<String, dynamic> json) => BetaProject(
        id: jString(json['id']),
        name: jString(json['name']),
        desc: jString(json['desc']),
        visibility: jString(json['visibility']).isEmpty
            ? 'public'
            : jString(json['visibility']),
        isDefault: jBool(json['isDefault']),
        memberCount: jInt(json['memberCount']),
        itemCount: jInt(json['itemCount']),
        joined: jBool(json['joined']),
      );
}

/// 积分流水（公开）。delta 为正表示加，为负表示撤回/扣回。
class BetaPointLog {
  const BetaPointLog({
    this.id = '',
    this.delta = 0,
    this.before = 0,
    this.after = 0,
    this.reason = '',
    this.level = '',
    this.by = '',
    this.at = 0,
  });

  final String id;
  final int delta;
  final int before;
  final int after;
  final String reason;
  final String level;
  final String by;
  final int at;

  factory BetaPointLog.fromJson(Map<String, dynamic> json) => BetaPointLog(
        id: jString(json['id']),
        delta: jInt(json['delta']),
        before: jInt(json['before']),
        after: jInt(json['after']),
        reason: jString(json['reason']),
        level: jString(json['level']),
        by: jString(json['by']),
        at: jInt(json['at']),
      );
}

/// 管理员回复。
class BetaReply {
  const BetaReply({
    this.id = '',
    this.by = 'admin',
    this.nickname = '',
    this.content = '',
    this.at = 0,
  });

  final String id;
  final String by;
  final String nickname;
  final String content;
  final int at;

  factory BetaReply.fromJson(Map<String, dynamic> json) => BetaReply(
        id: jString(json['id']),
        by: jString(json['by']),
        nickname: jString(json['nickname']),
        content: jString(json['content']),
        at: jInt(json['at']),
      );
}

/// 回访任务：管理员发起后，用户需提交一条新的反馈并关联原反馈。
class BetaRevisit {
  const BetaRevisit({
    this.at = 0,
    this.message = '',
    this.points = 0,
    this.rewarded = false,
    this.linkedItemId = '',
    this.pending = false,
  });

  final int at;
  final String message;
  final int points;
  final bool rewarded;
  final String linkedItemId;
  final bool pending;

  factory BetaRevisit.fromJson(Map<String, dynamic> json) => BetaRevisit(
        at: jInt(json['at']),
        message: jString(json['message']),
        points: jInt(json['points']),
        rewarded: jBool(json['rewarded']),
        linkedItemId: jString(json['linkedItemId']),
        pending: jBool(json['pending']),
      );
}

/// 段位（Lv1-7），只由「测试服同步到正式服的累计积分」决定。
class BetaRank {
  const BetaRank({
    this.userId = '',
    this.score = 0,
    this.level = 1,
    this.levelName = 'Lv1',
    this.threshold = 0,
    this.nextThreshold,
    this.nextName = '',
    this.gap = 0,
    this.levels = const [],
  });

  final String userId;
  final int score;
  final int level;
  final String levelName;
  final int threshold;
  final int? nextThreshold;
  final String nextName;
  final int gap;
  final List<BetaRankLevel> levels;

  factory BetaRank.fromJson(Map<String, dynamic> json) => BetaRank(
        userId: jString(json['userId']),
        score: jInt(json['score']),
        level: jInt(json['level']) == 0 ? 1 : jInt(json['level']),
        levelName: jString(json['levelName']).isEmpty
            ? 'Lv1'
            : jString(json['levelName']),
        threshold: jInt(json['threshold']),
        nextThreshold: json['nextThreshold'] == null
            ? null
            : jInt(json['nextThreshold']),
        nextName: jString(json['nextName']),
        gap: jInt(json['gap']),
        levels: jList(json['levels'])
            .whereType<Map<String, dynamic>>()
            .map(BetaRankLevel.fromJson)
            .toList(),
      );
}

class BetaRankLevel {
  const BetaRankLevel({this.level = 1, this.name = '', this.threshold = 0});

  final int level;
  final String name;
  final int threshold;

  factory BetaRankLevel.fromJson(Map<String, dynamic> json) => BetaRankLevel(
        level: jInt(json['level']),
        name: jString(json['name']),
        threshold: jInt(json['threshold']),
      );
}

/// 列表项（不带正文）。
class BetaItemBrief {
  const BetaItemBrief({
    required this.id,
    required this.title,
    required this.stage,
    required this.level,
    required this.reward,
    required this.paid,
    required this.nickname,
    required this.avatar,
    required this.imagesCount,
    required this.createTime,
    required this.updateTime,
    this.userId = '',
    this.projectId = 'general',
    this.projectName = '众测一般项目',
    this.projectVisibility = 'public',
    this.status = 'open',
    this.replyCount = 0,
    this.revisitOf = '',
    this.revisit,
  });

  final String id;
  final String title;
  final String stage;
  final String level;
  final int reward;
  final bool paid;
  final String nickname;
  final String avatar;
  final int imagesCount;
  final int createTime;
  final int updateTime;
  final String userId;
  final String projectId;
  final String projectName;
  final String projectVisibility;

  /// open / withdrawn
  final String status;
  final int replyCount;
  final String revisitOf;
  final BetaRevisit? revisit;

  bool get isWithdrawn => status == 'withdrawn';

  factory BetaItemBrief.fromJson(Map<String, dynamic> json) => BetaItemBrief(
        id: jString(json['id']),
        title: jString(json['title']),
        stage: jString(json['stage']),
        level: jString(json['level']),
        reward: jInt(json['reward']),
        paid: jBool(json['paid']),
        nickname: jString(json['nickname']),
        avatar: jString(json['avatar']),
        imagesCount: jInt(json['images']),
        createTime: jInt(json['createTime']),
        updateTime: jInt(json['updateTime']),
        userId: jString(json['userId']),
        projectId: jString(json['projectId']).isEmpty
            ? 'general'
            : jString(json['projectId']),
        projectName: jString(json['projectName']).isEmpty
            ? '众测一般项目'
            : jString(json['projectName']),
        projectVisibility: jString(json['projectVisibility']).isEmpty
            ? 'public'
            : jString(json['projectVisibility']),
        status: jString(json['status']).isEmpty ? 'open' : jString(json['status']),
        replyCount: jInt(json['replyCount']),
        revisitOf: jString(json['revisitOf']),
        revisit: json['revisit'] is Map<String, dynamic>
            ? BetaRevisit.fromJson(json['revisit'] as Map<String, dynamic>)
            : null,
      );
}

/// 处理日志（detail.logs）。
class BetaLog {
  const BetaLog({required this.stage, required this.by, required this.note});

  final String stage;
  final String by;
  final String note;

  factory BetaLog.fromJson(Map<String, dynamic> json) => BetaLog(
        stage: jString(json['stage']),
        by: jString(json['by']),
        note: jString(json['note']),
      );
}

/// 详情（brief + 正文等）。
class BetaItemDetail {
  const BetaItemDetail({
    required this.brief,
    required this.content,
    required this.steps,
    required this.expect,
    required this.device,
    required this.contact,
    required this.imageList,
    required this.rewardNote,
    required this.logs,
    this.pointLogs = const [],
    this.replies = const [],
    this.withdrawable = false,
    this.revisitOf = '',
    this.followups = const [],
  });

  final BetaItemBrief brief;
  final String content;
  final String steps;
  final String expect;
  final String device;
  final String contact;
  final List<String> imageList;
  final String rewardNote;
  final List<BetaLog> logs;
  final List<BetaPointLog> pointLogs;
  final List<BetaReply> replies;

  /// 用户能否撤回（未结案、未处于撤回状态）
  final bool withdrawable;
  final String revisitOf;
  final List<String> followups;

  factory BetaItemDetail.fromJson(Map<String, dynamic> json) => BetaItemDetail(
        brief: BetaItemBrief.fromJson(json),
        content: jString(json['content']),
        steps: jString(json['steps']),
        expect: jString(json['expect']),
        device: jString(json['device']),
        contact: jString(json['contact']),
        imageList: jStringList(json['imageList']),
        rewardNote: jString(json['rewardNote']),
        logs: jList(json['logs'])
            .whereType<Map<String, dynamic>>()
            .map(BetaLog.fromJson)
            .toList(),
        pointLogs: jList(json['pointLogs'])
            .whereType<Map<String, dynamic>>()
            .map(BetaPointLog.fromJson)
            .toList(),
        replies: jList(json['replies'])
            .whereType<Map<String, dynamic>>()
            .map(BetaReply.fromJson)
            .toList(),
        withdrawable: jBool(json['withdrawable']),
        revisitOf: jString(json['revisitOf']),
        followups: jStringList(json['followups']),
      );
}

/// /beta-api/bootstrap 的 data。
class BetaBootstrap {
  const BetaBootstrap({
    required this.enabled,
    required this.meta,
    required this.stats,
    this.projects = const [],
    this.isAdmin = false,
    this.revisitPoints = 15,
  });

  final bool enabled;
  final BetaMeta meta;
  final BetaStats stats;
  final List<BetaProject> projects;
  final bool isAdmin;
  final int revisitPoints;

  factory BetaBootstrap.fromJson(Map<String, dynamic> json) {
    final config = json['config'] is Map<String, dynamic>
        ? json['config'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final stats = json['stats'] is Map<String, dynamic>
        ? json['stats'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final me = json['me'] is Map<String, dynamic>
        ? json['me'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return BetaBootstrap(
      enabled: jBool(config['enabled']),
      meta: BetaMeta.fromJson(config),
      stats: BetaStats.fromJson(stats),
      projects: jList(json['projects'])
          .whereType<Map<String, dynamic>>()
          .map(BetaProject.fromJson)
          .toList(),
      isAdmin: jBool(me['isAdmin']),
      revisitPoints: jInt(config['revisitPoints']) == 0
          ? 15
          : jInt(config['revisitPoints']),
    );
  }
}

/// 全局暗水印配置（/beta-api/config）。
class BetaWatermarkConfig {
  const BetaWatermarkConfig({
    this.enabled = false,
    this.minVersionCode = 0,
    this.opacity = 0.06,
    this.rotate = -22,
    this.gap = 180,
  });

  final bool enabled;
  final int minVersionCode;
  final double opacity;
  final double rotate;
  final int gap;

  static const BetaWatermarkConfig off = BetaWatermarkConfig();

  factory BetaWatermarkConfig.fromJson(Map<String, dynamic> json) {
    final wm = json['watermark'] is Map<String, dynamic>
        ? json['watermark'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return BetaWatermarkConfig(
      enabled: jBool(wm['enabled']),
      minVersionCode: jInt(wm['minVersionCode']),
      opacity: (wm['opacity'] as num?)?.toDouble() ?? 0.06,
      rotate: (wm['rotate'] as num?)?.toDouble() ?? -22,
      gap: jInt(wm['gap']) == 0 ? 180 : jInt(wm['gap']),
    );
  }
}

/// /beta-api/list 的 data。
class BetaListPage {
  const BetaListPage({
    required this.items,
    required this.cursor,
    required this.hasMore,
    required this.total,
  });

  final List<BetaItemBrief> items;
  final int cursor;
  final bool hasMore;
  final int total;

  factory BetaListPage.fromJson(Map<String, dynamic> json) => BetaListPage(
        items: jList(json['results'])
            .whereType<Map<String, dynamic>>()
            .map(BetaItemBrief.fromJson)
            .toList(),
        cursor: jInt(json['cursor']),
        hasMore: jBool(json['hasMore']),
        total: jInt(json['total']),
      );
}
