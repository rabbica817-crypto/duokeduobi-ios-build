import 'json.dart';

/// 下载中心（/download-api/bootstrap）的数据模型。
///
/// 服务端按请求里的 X-User-Token 判定可见性：未登录只能看到 release，
/// 登录后能看到 beta，进了内测白名单才能看到 closed。所以 [versions]
/// 已经是被服务端过滤过的「我能下的版本」，客户端不要再做渠道判断。
/// [locked] 里是被挡掉的数量，用来提示「登录后还能看到 N 个版本」。

class DownloadVersion {
  const DownloadVersion({
    required this.id,
    required this.version,
    required this.channel,
    required this.channelLabel,
    required this.channelShort,
    required this.product,
    required this.platform,
    required this.platformLabel,
    required this.platformEmoji,
    required this.size,
    required this.notes,
    required this.force,
    required this.hasLink,
    required this.releaseTime,
    required this.downloads,
    required this.build,
  });

  final String id;
  final String version;
  final String channel;
  final String channelLabel;
  final String channelShort;
  final String product;
  final String platform;
  final String platformLabel;
  final String platformEmoji;
  final String size;
  final String notes;
  final bool force;
  final bool hasLink;
  final int releaseTime;
  final int downloads;
  final int build;

  bool get isRelease => channel == 'release';
  bool get isForum => product == 'forum';

  /// 更新时间，格式化成 YYYY-MM-DD，不引入 intl 依赖（补丁里加不了新包）。
  String get dateLabel {
    if (releaseTime <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(releaseTime);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  /// notes 里第一行当摘要，展开后才显示全文。
  String get summary {
    final text = notes.trim();
    if (text.isEmpty) return '暂无更新说明';
    final firstLine = text.split('\n').first.trim();
    return firstLine.isEmpty ? '暂无更新说明' : firstLine;
  }

  factory DownloadVersion.fromJson(dynamic value) {
    final json = jMap(value);
    return DownloadVersion(
      id: jString(json['id']),
      version: jString(json['version']),
      channel: jString(json['channel']),
      channelLabel: jString(json['channelLabel']),
      channelShort: jString(json['channelShort']),
      product: jString(json['product']),
      platform: jString(json['platform']),
      platformLabel: jString(json['platformLabel']),
      platformEmoji: jString(json['platformEmoji']),
      size: jString(json['size']),
      notes: jString(json['notes']),
      force: jBool(json['force']),
      hasLink: jBool(json['hasLink']),
      releaseTime: jInt(json['releaseTime']),
      downloads: jInt(json['downloads']),
      build: jInt(json['build']),
    );
  }
}

class DownloadChannel {
  const DownloadChannel({
    required this.key,
    required this.label,
    required this.short,
    required this.hint,
    required this.needLogin,
    required this.needBeta,
  });

  final String key;
  final String label;
  final String short;
  final String hint;
  final bool needLogin;
  final bool needBeta;

  factory DownloadChannel.fromJson(dynamic value) {
    final json = jMap(value);
    return DownloadChannel(
      key: jString(json['key']),
      label: jString(json['label']),
      short: jString(json['short']),
      hint: jString(json['hint']),
      needLogin: jBool(json['needLogin']),
      needBeta: jBool(json['needBeta']),
    );
  }
}

class DownloadConfig {
  const DownloadConfig({
    required this.title,
    required this.subtitle,
    required this.notice,
  });

  final String title;
  final String subtitle;
  final String notice;

  factory DownloadConfig.fromJson(dynamic value) {
    final json = jMap(value);
    return DownloadConfig(
      title: jString(json['title']),
      subtitle: jString(json['subtitle']),
      notice: jString(json['notice']),
    );
  }
}

class DownloadMe {
  const DownloadMe({
    required this.loggedIn,
    required this.nickname,
    required this.beta,
    required this.isAdmin,
  });

  final bool loggedIn;
  final String nickname;
  final bool beta;
  final bool isAdmin;

  factory DownloadMe.fromJson(dynamic value) {
    final json = jMap(value);
    return DownloadMe(
      loggedIn: jBool(json['loggedIn']),
      nickname: jString(json['nickname']),
      beta: jBool(json['beta']),
      isAdmin: jBool(json['isAdmin']),
    );
  }
}

class DownloadBootstrap {
  const DownloadBootstrap({
    required this.config,
    required this.me,
    required this.channels,
    required this.versions,
    required this.locked,
  });

  final DownloadConfig config;
  final DownloadMe me;
  final List<DownloadChannel> channels;
  final List<DownloadVersion> versions;
  final Map<String, int> locked;

  int get lockedCount => locked.values.fold(0, (sum, n) => sum + n);

  /// 给「渠道说明」用：按 key 取 hint。
  String hintOf(String channel) {
    for (final c in channels) {
      if (c.key == channel) return c.hint;
    }
    return '';
  }

  factory DownloadBootstrap.fromJson(dynamic value) {
    final json = jMap(value);
    final locked = <String, int>{};
    jMap(json['locked']).forEach((key, v) {
      locked[key] = jInt(v);
    });
    return DownloadBootstrap(
      config: DownloadConfig.fromJson(json['config']),
      me: DownloadMe.fromJson(json['me']),
      channels: jList(json['channels'])
          .map(DownloadChannel.fromJson)
          .toList(growable: false),
      versions: jList(json['versions'])
          .map(DownloadVersion.fromJson)
          .toList(growable: false),
      locked: locked,
    );
  }
}
