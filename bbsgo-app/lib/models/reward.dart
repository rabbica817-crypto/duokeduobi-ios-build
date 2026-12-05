import 'json.dart';

/// 一次热更新礼包领取的结果。
///
/// 服务端是幂等的：同一个账号重复请求只会返回 [reason] = `already`，
/// 不会重复加分，也不会报错，所以客户端可以放心重试。
class RewardClaim {
  const RewardClaim({
    required this.granted,
    required this.reason,
    required this.points,
    required this.balance,
  });

  /// 这次请求是否真的加分了
  final bool granted;

  /// `new` 本次新发 / `already` 之前已领过
  final String reason;

  /// 该礼包的积分数（已领过时是当时发的数）
  final int points;

  /// 加完之后的余额
  final int balance;

  factory RewardClaim.fromJson(Map<String, dynamic> json) {
    return RewardClaim(
      granted: jBool(json['granted']),
      reason: jString(json['reason']),
      points: jInt(json['points']),
      balance: jInt(json['balance']),
    );
  }
}
