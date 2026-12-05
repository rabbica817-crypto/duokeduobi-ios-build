import 'beta.dart';
import 'json.dart';

/// 测试专区的一个子栏：公告 / 悬赏征集 / 技术验证 / 问卷调研。
class TsSection {
  const TsSection({required this.key, required this.name, this.emoji = ''});

  final String key;
  final String name;
  final String emoji;

  factory TsSection.fromJson(Map<String, dynamic> json) => TsSection(
        key: jString(json['key']),
        name: jString(json['name']),
        emoji: jString(json['emoji']),
      );
}

/// 帖子按钮的类型：url / project / survey / shop / copy / post。
class TsButtonType {
  const TsButtonType({required this.key, required this.name});

  final String key;
  final String name;

  factory TsButtonType.fromJson(Map<String, dynamic> json) => TsButtonType(
        key: jString(json['key']),
        name: jString(json['name']),
      );
}

class TsButton {
  const TsButton({this.label = '', this.type = 'url', this.value = ''});

  final String label;
  final String type;
  final String value;

  factory TsButton.fromJson(Map<String, dynamic> json) => TsButton(
        label: jString(json['label']),
        type: jString(json['type']).isEmpty ? 'url' : jString(json['type']),
        value: jString(json['value']),
      );
}

/// 测试项目（当前用户参加的项目）。
class TsProject {
  const TsProject({
    required this.id,
    required this.name,
    this.desc = '',
    this.memberCount = 0,
    this.joined = false,
  });

  final String id;
  final String name;
  final String desc;
  final int memberCount;
  final bool joined;

  factory TsProject.fromJson(Map<String, dynamic> json) => TsProject(
        id: jString(json['id']),
        name: jString(json['name']),
        desc: jString(json['desc']),
        memberCount: jInt(json['memberCount']),
        joined: jBool(json['joined']),
      );
}

class TsPostBrief {
  const TsPostBrief({
    required this.id,
    required this.projectId,
    required this.section,
    required this.title,
    this.createTime = 0,
    this.updateTime = 0,
  });

  final String id;
  final String projectId;
  final String section;
  final String title;
  final int createTime;
  final int updateTime;

  factory TsPostBrief.fromJson(Map<String, dynamic> json) => TsPostBrief(
        id: jString(json['id']),
        projectId: jString(json['projectId']),
        section: jString(json['section']),
        title: jString(json['title']),
        createTime: jInt(json['createTime']),
        updateTime: jInt(json['updateTime']),
      );
}

class TsPost {
  const TsPost({
    required this.id,
    required this.projectId,
    required this.section,
    required this.title,
    this.content = '',
    this.buttons = const [],
    this.confirmCount = 0,
    this.confirmed = false,
    this.createTime = 0,
    this.updateTime = 0,
  });

  final String id;
  final String projectId;
  final String section;
  final String title;
  final String content;
  final List<TsButton> buttons;
  final int confirmCount;
  final bool confirmed;
  final int createTime;
  final int updateTime;

  factory TsPost.fromJson(Map<String, dynamic> json) => TsPost(
        id: jString(json['id']),
        projectId: jString(json['projectId']),
        section: jString(json['section']),
        title: jString(json['title']),
        content: jString(json['content']),
        buttons: jList(json['buttons'])
            .whereType<Map<String, dynamic>>()
            .map(TsButton.fromJson)
            .toList(),
        confirmCount: jInt(json['confirmCount']),
        confirmed: jBool(json['confirmed']),
        createTime: jInt(json['createTime']),
        updateTime: jInt(json['updateTime']),
      );
}

/// 测试项目内的众测反馈。
class TsFeedback {
  const TsFeedback({
    required this.id,
    required this.projectId,
    required this.title,
    this.status = 'pending',
    this.points = 0,
    this.content = '',
    this.steps = '',
    this.expect = '',
    this.device = '',
    this.images = const [],
    this.reviewNote = '',
    this.revisitOf = '',
    this.createTime = 0,
  });

  final String id;
  final String projectId;
  final String title;
  final String status; // pending / approved / rejected
  final int points;
  final String content;
  final String steps;
  final String expect;
  final String device;
  final List<String> images;
  final String reviewNote;
  final String revisitOf;
  final int createTime;

  bool get pending => status == 'pending';
  bool get approved => status == 'approved';

  factory TsFeedback.fromJson(Map<String, dynamic> json) => TsFeedback(
        id: jString(json['id']),
        projectId: jString(json['projectId']),
        title: jString(json['title']),
        status: jString(json['status']).isEmpty ? 'pending' : jString(json['status']),
        points: jInt(json['points']),
        content: jString(json['content']),
        steps: jString(json['steps']),
        expect: jString(json['expect']),
        device: jString(json['device']),
        images: jStringList(json['images']),
        reviewNote: jString(json['reviewNote']),
        revisitOf: jString(json['revisitOf']),
        createTime: jInt(json['createTime']),
      );
}

/// 可关联的原反馈（管理员已发起回访）。
class TsRevisitOption {
  const TsRevisitOption({required this.id, required this.title});

  final String id;
  final String title;

  factory TsRevisitOption.fromJson(Map<String, dynamic> json) => TsRevisitOption(
        id: jString(json['id']),
        title: jString(json['title']),
      );
}

/// /testserver-api/me —— 测试专区开关与项目列表。
class TsMe {
  const TsMe({
    this.loggedIn = false,
    this.enabled = false,
    this.whitelisted = false,
    this.isAdmin = false,
    this.barText = '测试专区',
    this.bar2Text = '',
    this.bar2ProjectId = '',
    this.hotVersion = '',
    this.rank,
    this.sections = const [],
    this.buttonTypes = const [],
    this.projects = const [],
  });

  final bool loggedIn;
  final bool enabled;
  final bool whitelisted;
  final bool isAdmin;
  final String barText;

  /// 第三个栏（独立测试项目）的名称；为空表示后台未启用
  final String bar2Text;

  /// 第三个栏绑定的测试项目 ID；为空表示后台未启用
  final String bar2ProjectId;
  final String hotVersion;
  final BetaRank? rank;
  final List<TsSection> sections;
  final List<TsButtonType> buttonTypes;
  final List<TsProject> projects;

  factory TsMe.fromJson(Map<String, dynamic> json) => TsMe(
        loggedIn: jBool(json['loggedIn']),
        enabled: jBool(json['enabled']),
        whitelisted: jBool(json['whitelisted']),
        isAdmin: jBool(json['isAdmin']),
        barText: jString(json['barText']).isEmpty
            ? '测试专区'
            : jString(json['barText']),
        bar2Text: jString(json['bar2Text']),
        bar2ProjectId: jString(json['bar2ProjectId']),
        hotVersion: jString(json['hotVersion']),
        rank: json['rank'] is Map<String, dynamic>
            ? BetaRank.fromJson(json['rank'] as Map<String, dynamic>)
            : null,
        sections: jList(json['sections'])
            .whereType<Map<String, dynamic>>()
            .map(TsSection.fromJson)
            .toList(),
        buttonTypes: jList(json['buttonTypes'])
            .whereType<Map<String, dynamic>>()
            .map(TsButtonType.fromJson)
            .toList(),
        projects: jList(json['projects'])
            .whereType<Map<String, dynamic>>()
            .map(TsProject.fromJson)
            .toList(),
      );
}
