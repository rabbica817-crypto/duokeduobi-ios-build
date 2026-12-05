import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../config/app_version.dart';
import '../state/session.dart';

/// 领取结果，给 UI 决定弹什么提示。
enum RewardStatus {
  /// 这次真的加到账了
  granted,

  /// 之前已经领过（服务端说的），本地标记已落定
  already,

  /// 现在不该领：没登录 / 冷却中 / 已领过
  skipped,

  /// 这次没成，下次启动或下次回到前台再试
  failed,
}

class RewardOutcome {
  const RewardOutcome(
    this.status, {
    this.points = 0,
    this.balance = 0,
    this.message,
  });

  final RewardStatus status;
  final int points;
  final int balance;
  final String? message;

  bool get showsToast => status == RewardStatus.granted;
}

/// 热更新礼包：装上新版 APK 的账号，各领一次 100 积分。
///
/// 三条硬要求：
///   1. **不重复发** —— 服务端 data/shop.json 里按「活动编号 + userId」记录，
///      加锁 + 落盘，重复请求只回 already。本地标记只是省一次请求，不是依据。
///   2. **不丢** —— 只有服务端明确说「发了」或「早发过」才写本地标记；
///      断网、超时、5xx 一律不写，下次启动再试。最坏情况是多请求几次，
///      不会出现「该发没发」。
///   3. **不打扰** —— 失败静默重试，带冷却，避免每次切前台都打接口。
class RewardClaimer {
  RewardClaimer._();

  /// 与后端 shop.mjs 的 config.hotupdateRewardCampaign 保持一致。
  ///
  /// 这是「活动编号」，不是版本号，**发出去就永远不要改**：
  /// 改了之后老用户会被当成新用户再领一次（重复发积分），
  /// 而已经领过的账号在服务端那本账里还挂在旧编号下，新编号反而查不到记录。
  /// 所以哪怕客户端已经升到 2.0，这个字符串也保持原样。
  static const String campaign = 'hotupdate-3.5.0';

  /// 与后端 shop.mjs 的 REWARD_PROOF_SECRET 保持一致。
  /// 改任一边都要同步改另一边，否则所有人都会 403。
  static const String _proofSecret = 'bbsgo-hotupdate-2026-11-23-7f3a9c1e5b2d4a68';

  /// 报给服务端存档用的版本号，跟 pubspec 的 versionName 保持一致
  static const String _appVersion = kAppVersionString;

  /// 本地「已领过」标记
  static const String _doneKey = 'reward.$campaign.done';

  /// 下次允许重试的时间戳（毫秒）
  static const String _nextKey = 'reward.$campaign.nextTryAt';

  /// 普通失败（断网 / 超时 / 5xx）后多久才允许再打接口
  static const Duration _retryGap = Duration(minutes: 10);

  /// 通行证校验失败（403）冷却更久：多半是两端密钥不一致，密集重试没意义
  static const Duration _mismatchGap = Duration(hours: 1);

  static bool _running = false;

  /// 通行证 = HMAC-SHA256(密钥, "reward:活动编号")，换活动编号会自动变。
  /// 它拦的是「没装补丁却拿 curl 直接打接口」的人。
  static String get proof {
    final mac = Hmac(sha256, utf8.encode(_proofSecret));
    return mac.convert(utf8.encode('reward:$campaign')).toString();
  }

  /// 尝试领取。[force] 用于「用户主动点」的场景，跳过冷却。
  static Future<RewardOutcome> maybeClaim({bool force = false}) async {
    if (_running) return const RewardOutcome(RewardStatus.skipped);
    // 没登录就不试，也不写任何标记 —— 等用户登录后会自动再来一次
    if (!Session.instance.isLoggedIn) {
      return const RewardOutcome(RewardStatus.skipped);
    }

    _running = true;
    final now = DateTime.now().millisecondsSinceEpoch;
    // 提前拿到，catch 里也要用（这个实例是缓存的，不贵）
    final prefs = await SharedPreferences.getInstance();
    try {
      if (prefs.getBool(_doneKey) ?? false) {
        return const RewardOutcome(RewardStatus.skipped);
      }
      if (!force && now < (prefs.getInt(_nextKey) ?? 0)) {
        return const RewardOutcome(RewardStatus.skipped);
      }

      final claim = await ShopApi.claimReward(
        campaign: campaign,
        proof: proof,
        version: _appVersion,
      );

      // 服务端表态了才落定本地标记
      await prefs.setBool(_doneKey, true);
      await prefs.remove(_nextKey);
      if (claim.granted) {
        return RewardOutcome(
          RewardStatus.granted,
          points: claim.points,
          balance: claim.balance,
        );
      }
      return RewardOutcome(
        RewardStatus.already,
        points: claim.points,
        balance: claim.balance,
      );
    } on ApiException catch (error) {
      // 409：服务端已经把活动编号换成下一期，我们这版落后了；
      // 410：活动停止发放。都不是网络抖动，继续重试没意义。
      if (error.status == 409 || error.status == 410) {
        await prefs.setBool(_doneKey, true);
        return RewardOutcome(RewardStatus.skipped, message: error.message);
      }
      final gap = error.status == 403 ? _mismatchGap : _retryGap;
      await prefs.setInt(_nextKey, now + gap.inMilliseconds);
      return RewardOutcome(RewardStatus.failed, message: error.message);
    } catch (error) {
      // 断网 / 超时 / 解析失败：不写 done，下次再来
      await prefs.setInt(_nextKey, now + _retryGap.inMilliseconds);
      return RewardOutcome(RewardStatus.failed, message: error.toString());
    } finally {
      _running = false;
    }
  }

  /// 调试用：清掉本地标记，下次调用会重新打接口（服务端仍然只发一次）
  static Future<void> resetLocalState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_doneKey);
    await prefs.remove(_nextKey);
  }
}
