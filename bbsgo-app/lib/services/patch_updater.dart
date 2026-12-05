import 'dart:async';
import 'dart:io' show exit;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import '../api/endpoints.dart';
import '../config/app_version.dart';

/// 手动检查更新的结果，供界面决定弹什么提示。
enum ManualCheckResult {
  /// 已是最新，没有补丁可下。
  upToDate,

  /// 走完了「问下载 → 下载 → 问重启」全套流程。
  handled,

  /// 用户点了「稍后」，什么都没做。
  dismissed,

  /// 当前安装包没有更新器（普通 flutter build 或非 Shorebird 包）。
  unavailable,

  /// 检查失败（网络、中转站挂了等）。
  failed,

  /// 已经有弹框正在处理，本次忽略。
  busy,
}

/// 热更新（Shorebird 补丁）自检与提示。
///
/// 行为约定：
/// * **每次冷启动**查一次有没有新补丁；有就弹框问要不要下载，下完提示重启。
/// * 切回前台时如果距上次检查超过 [resumeCooldown]，再静默查一次
///   （防止用户挂着应用好几天收不到更新）。
/// * 用普通 `flutter build` 打出来的包（没有 Shorebird 引擎）时
///   `isAvailable == false`，整个模块静默跳过，不打扰开发调试。
///
/// ⚠️ 两条必须遵守的约束（踩过就知道疼）：
/// 1. **绝不能在启动路径上 `await` 检查**。官方文档明确写了这是网络调用，
///    在 `initState` 里等它会让应用卡死在开屏页。所以下面全部用 `.then` /
///    `unawaited`，一行都不阻塞首帧。
/// 2. **同一个进程只自动弹一次**。否则每次切回前台都弹框，用户会砸手机。
class PatchUpdater {
  PatchUpdater._();

  static final PatchUpdater instance = PatchUpdater._();

  /// 切回前台重新检查的最小间隔。
  static const Duration resumeCooldown = Duration(hours: 6);

  /// 静默自愈的最小间隔，避免每次启动都发一次网络请求。
  static const Duration _selfHealCooldown = Duration(hours: 12);

  /// prefs 键：已经为哪个补丁号弹过「补丁已就绪」。
  static const String _kPromptedPatch = 'patch_prompted_number';

  /// prefs 键：上次静默自愈的时间戳（毫秒）。
  static const String _kSelfHealAt = 'patch_self_heal_at';

  final ShorebirdUpdater _updater = ShorebirdUpdater();

  /// 当前**正在运行**的补丁号。0 表示跑的是基线安装包（没有补丁）。
  /// 「我的」页页脚监听它显示 `· 热更 L2`。
  ///
  /// 注意：下载完新补丁后这个值**不会立刻变**，要等用户重启进程，
  /// 因为下一个补丁还没开始跑。这是 Shorebird 的机制，不是 bug。
  final ValueNotifier<int> currentPatch = ValueNotifier<int>(0);

  bool _checkedThisProcess = false;
  DateTime? _lastCheckedAt;
  bool _dialogOpen = false;

  /// 把当前补丁号读出来刷新 [currentPatch]。纯本地读取，不发网络请求。
  Future<void> refreshCurrentPatch() async {
    if (!_updater.isAvailable) return;
    try {
      final patch = await _updater.readCurrentPatch();
      currentPatch.value = patch?.number ?? 0;
    } catch (_) {
      // 读不到就保持原值，不影响任何功能
    }
  }

  /// 启动自检。**调用方不要 await**，直接调完往下走。
  ///
  /// [force] 为 true 时（切回前台）走冷却判定，冷却期内直接返回。
  Future<void> checkOnLaunch(
    BuildContext context, {
    bool force = false,
  }) async {
    if (!_updater.isAvailable) return;

    if (force) {
      final last = _lastCheckedAt;
      if (last != null &&
          DateTime.now().difference(last) < resumeCooldown) {
        return;
      }
    } else {
      if (_checkedThisProcess) return;
      _checkedThisProcess = true;
    }

    await _runCheck(context);
  }

  /// 用户手动点「检查更新」时调用，把结果交回给调用方去 toast。
  ///
  /// 与 [checkOnLaunch] 的区别：不受「本进程只自动查一次」的限制，
  /// 用户想点几次点几次。
  Future<ManualCheckResult> manualCheck(BuildContext context) async {
    if (_dialogOpen) return ManualCheckResult.busy;
    final result = await _runCheck(context);
    // 手动查过了，就把前台冷却也顺延掉，免得刚关掉弹框切个前台又查一遍
    _lastCheckedAt = DateTime.now();
    return result;
  }

  /// 真正的检查 + 提示流程，自动和手动共用。
  Future<ManualCheckResult> _runCheck(BuildContext context) async {
    if (_dialogOpen) return ManualCheckResult.busy;
    if (!_updater.isAvailable) return ManualCheckResult.unavailable;

    _lastCheckedAt = DateTime.now();

    final UpdateStatus status;
    try {
      status = await _updater.checkForUpdate();
    } catch (_) {
      // 网络抖动 / 中转站临时不可用：静默失败，下次启动或下次前台再试。
      // 自动检查时绝不提示用户，补丁检查失败不该影响正常使用。
      return ManualCheckResult.failed;
    }
    if (!context.mounted) return ManualCheckResult.dismissed;

    switch (status) {
      case UpdateStatus.unavailable:
        return ManualCheckResult.unavailable;

      case UpdateStatus.upToDate:
        await refreshCurrentPatch();
        return ManualCheckResult.upToDate;

      case UpdateStatus.outdated:
        final wanted = await _confirmDownload(context);
        if (!wanted || !context.mounted) return ManualCheckResult.dismissed;
        await _downloadThenPromptRestart(context);
        return ManualCheckResult.handled;

      case UpdateStatus.restartRequired:
        // 引擎认为「下一个补丁和当前跑的不一样，得重启」。但这句话有两种可能：
        //   a) 真的刚下好、还没重启 —— 该弹框；
        //   b) 用户已经点过重启，但补丁没被 boot 起来 —— 这时候再弹就是死循环。
        // 后者就是用户踩到的 bug，所以这里不能直接弹，必须先分辨。
        return _handleRestartRequired(context);
    }
  }

  /// 分辨「该弹重启框」还是「上次重启没生效」。
  ///
  /// Shorebird 的判定标准是 `current != next`。如果用户在弹框里点了重启，
  /// 但新进程起来后 `current` 还是 0，说明补丁没被应用（多半是旧版
  /// 「立即重启」只用 `SystemNavigator.pop()` 结束 Activity、进程还赖在后台，
  /// 再次点图标不算冷启动，引擎没机会 boot 补丁）。
  ///
  /// 处理策略：
  /// * `current == next` → 引擎误报，直接当最新，绝不弹框。
  /// * 这个补丁号已经提示过一次 → 说明重启没生效，**不再弹框打扰用户**，
  ///   转为静默自愈（重新落盘一次），反正页脚会显示真实补丁号。
  /// * 首次遇到 → 正常弹框，并记下「已为这个补丁号提示过」。
  Future<ManualCheckResult> _handleRestartRequired(BuildContext context) async {
    final current = (await _safeReadPatch(isNext: false)) ?? 0;
    final next = (await _safeReadPatch(isNext: true)) ?? 0;

    // 已经在跑这个补丁了，引擎还报 restartRequired 属于误报，清掉记录当最新。
    if (current == next) {
      currentPatch.value = current;
      await _clearPrompted();
      return ManualCheckResult.upToDate;
    }

    final prompted = await _readPrompted();
    if (prompted == next) {
      // 已经为补丁 next 提示过重启，用户也点了，但补丁仍然没生效：
      // 宁可安静地留一个「下次真冷启动再说」，也不要拿同一个框反复砸用户。
      await _silentSelfHeal(next);
      return ManualCheckResult.upToDate;
    }

    await _writePrompted(next);
    if (!context.mounted) return ManualCheckResult.dismissed;
    await _promptRestart(context);
    return ManualCheckResult.handled;
  }

  /// 读当前/待应用补丁号，读失败返回 null（不抛异常污染调用方）。
  Future<int?> _safeReadPatch({required bool isNext}) async {
    try {
      final patch =
          isNext ? await _updater.readNextPatch() : await _updater.readCurrentPatch();
      return patch?.number;
    } catch (_) {
      return null;
    }
  }

  /// 静默自愈：补丁文件明明在、却一直 boot 不起来时，重新走一次 update()
  /// 让引擎把磁盘状态刷成可引导的样子。全程不弹 UI、失败不提示。
  ///
  /// 加冷却是因为这个方法会被「每次冷启动」触发，没人希望它每次都发网络请求。
  Future<void> _silentSelfHeal(int targetPatch) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastAt = prefs.getInt(_kSelfHealAt);
      final now = DateTime.now().millisecondsSinceEpoch;
      if (lastAt != null && now - lastAt < _selfHealCooldown.inMilliseconds) {
        return;
      }
      await prefs.setInt(_kSelfHealAt, now);
      await _updater.update();
      await refreshCurrentPatch();
    } catch (_) {
      // 自愈失败就算了，用户下次真正冷启动（杀进程再开）依然会应用补丁。
    }
  }

  Future<bool> _confirmDownload(BuildContext context) async {
    // 并行拉一下本次补丁的 notes（后端 patchNotes 里存着 "latest" key）
    String? notesText;
    unawaited(() async {
      try {
        final r = await ShopApi.patchNotes(version: kAppVersion);
        final notes = r['notes'];
        if (notes is String && notes.isNotEmpty) notesText = notes;
      } catch (_) {}
    }());
    await Future.delayed(const Duration(milliseconds: 500));

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('发现新版本补丁'),
        content: Text(
          notesText != null && notesText!.isNotEmpty
              ? '新补丁已发布，下载后无需重装应用，重启即可生效。\n\n📋 更新日志：\n$notesText'
              : '新补丁已发布，下载后无需重装应用，重启即可生效。\n\n'
                '补丁体积很小（通常几百 KB），建议在 Wi-Fi 下更新。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('立即更新'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _downloadThenPromptRestart(BuildContext context) async {
    _dialogOpen = true;
    final navigator = Navigator.of(context, rootNavigator: true);
    var progressClosed = false;

    void closeProgress() {
      if (progressClosed) return;
      progressClosed = true;
      if (navigator.canPop()) navigator.pop();
    }

    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                ),
                SizedBox(width: 16),
                Expanded(child: Text('正在下载补丁…')),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      // 这一步才会真正把补丁拉下来（引擎自动更新时可能已经下过了，
      // 那 update() 会立刻返回）。
      await _updater.update();
      closeProgress();
      if (!context.mounted) return;
      await _promptRestart(context);
    } on UpdateException catch (error) {
      closeProgress();
      if (!context.mounted) return;
      _toast(context, '补丁更新失败：${error.message}');
    } catch (_) {
      closeProgress();
      if (!context.mounted) return;
      _toast(context, '补丁更新失败，请稍后再试');
    } finally {
      _dialogOpen = false;
    }
  }

  Future<void> _promptRestart(BuildContext context) async {
    final restart = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('补丁已就绪'),
        content: const Text(
          '新补丁下载完成。点「立即重启」会关闭应用，'
          '请再点一次桌面图标打开，新补丁就生效了。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('立即重启'),
          ),
        ],
      ),
    );

    if (restart != true) return;
    // ⚠️ 这里必须用 exit(0)，不能只用 SystemNavigator.pop()。
    //
    // SystemNavigator.pop() 在 Android 上只 finish 掉当前 Activity，
    // **宿主进程往往还赖在后台活着**；用户再点桌面图标时，系统可能复用
    // 这个还活着的进程，引擎没有重新初始化 → 补丁没被 boot → 下次启动
    // `current != next` 依然成立 → 又弹一次「补丁已就绪」，无限循环。
    // 用户报的就是这个 bug。
    //
    // exit(0) 直接终止 Dart VM 和整个进程，下次点图标是货真价实的冷启动，
    // 引擎必然重新走一遍 boot patch 流程。
    exit(0);
  }

  Future<int?> _readPrompted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(_kPromptedPatch);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writePrompted(int patchNumber) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kPromptedPatch, patchNumber);
    } catch (_) {
      // 写不进去最多是多弹一次框，不该影响主流程
    }
  }

  Future<void> _clearPrompted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getInt(_kPromptedPatch) != null) {
        await prefs.remove(_kPromptedPatch);
      }
    } catch (_) {
      // 同上
    }
  }

  void _toast(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}
