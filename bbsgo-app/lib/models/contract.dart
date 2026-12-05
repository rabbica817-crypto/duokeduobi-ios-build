import 'json.dart';

/// 待签 / 已发布的协议模板。正文是纯文本，PDF 由服务端排版。
class ContractTemplate {
  const ContractTemplate({
    required this.id,
    required this.version,
    required this.title,
    required this.body,
    required this.requireResign,
    required this.publishedAt,
  });

  final String id;
  final int version;
  final String title;
  final String body;
  final bool requireResign;
  final int publishedAt;

  factory ContractTemplate.fromJson(Map<String, dynamic> j) => ContractTemplate(
        id: jString(j['id']),
        version: jInt(j['version'], 1),
        title: jString(j['title']),
        body: jString(j['body']),
        requireResign: jBool(j['requireResign']),
        publishedAt: jInt(j['publishedAt']),
      );
}

/// 我的签署记录（仅展示用，PDF 通过票据另开）。
class ContractSignatureInfo {
  const ContractSignatureInfo({
    required this.id,
    required this.templateTitle,
    required this.templateVersion,
    required this.signedAt,
    required this.status,
    required this.reviewNote,
  });

  final String id;
  final String templateTitle;
  final int templateVersion;
  final int signedAt;
  final String status;
  final String reviewNote;

  bool get rejected => status == 'rejected';

  String get statusText {
    switch (status) {
      case 'approved':
        return '已通过核验';
      case 'rejected':
        return '未通过核验';
      default:
        return '待人工核验';
    }
  }

  factory ContractSignatureInfo.fromJson(Map<String, dynamic> j) =>
      ContractSignatureInfo(
        id: jString(j['id']),
        templateTitle: jString(j['templateTitle']),
        templateVersion: jInt(j['templateVersion'], 1),
        signedAt: jInt(j['signedAt']),
        status: jString(j['status']),
        reviewNote: jString(j['reviewNote']),
      );
}

/// /contract-api/bootstrap 的响应。
class ContractBootstrap {
  const ContractBootstrap({
    required this.enabled,
    required this.loggedIn,
    required this.isMember,
    required this.userId,
    required this.nickname,
    required this.hasEmail,
    required this.emailMasked,
    required this.pending,
    required this.signed,
  });

  final bool enabled;
  final bool loggedIn;
  final bool isMember;
  final String userId;
  final String nickname;

  /// 是否绑定了论坛邮箱。已绑定时验证码只发到绑定邮箱。
  final bool hasEmail;
  final String emailMasked;
  final List<ContractTemplate> pending;
  final List<ContractSignatureInfo> signed;

  static const empty = ContractBootstrap(
    enabled: false,
    loggedIn: false,
    isMember: false,
    userId: '',
    nickname: '',
    hasEmail: false,
    emailMasked: '',
    pending: <ContractTemplate>[],
    signed: <ContractSignatureInfo>[],
  );

  factory ContractBootstrap.fromJson(Map<String, dynamic> j) => ContractBootstrap(
        enabled: jBool(j['enabled']),
        loggedIn: jBool(j['loggedIn']),
        isMember: jBool(j['isMember']),
        userId: jString(j['userId']),
        nickname: jString(j['nickname']),
        hasEmail: jBool(j['hasEmail']),
        emailMasked: jString(j['emailMasked']),
        pending: jList(j['pending'])
            .whereType<Map<String, dynamic>>()
            .map(ContractTemplate.fromJson)
            .toList(),
        signed: jList(j['signed'])
            .whereType<Map<String, dynamic>>()
            .map(ContractSignatureInfo.fromJson)
            .toList(),
      );
}
