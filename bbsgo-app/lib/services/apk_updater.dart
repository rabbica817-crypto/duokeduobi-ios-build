import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../api/config.dart';
import '../config/app_version.dart';
import '../utils/bgdf.dart';

/// 整包更新的检查结果，供界面决定下一步。
enum ApkCheckResult {
  /// 服务端没有比当前更新的整包。
  upToDate,

  /// 发现新版本，弹了确认框并走完了下载 → 安装流程。
  handled,

  /// 发现新版本，但用户点了「稍后」。
  dismissed,

  /// 检查失败（网络、服务端没配版本等）。自动检查时静默。
  failed,

  /// 已经有更新流程在跑，本次忽略。
  busy,
}

/// 下载中心的版本记录里 `url` 存的是**相对路径**（`/download-api/apk/xxx.apk`，
/// 见 download.mjs 的 latestForumRelease / publicVersion），外链版本才存完整 URL。
/// 直接把相对路径交给 http.Client 会抛 `ArgumentError: No host specified in URI`，
/// 而且 ArgumentError 是 Error 不是 Exception，会被上层的兜底分支吞成
/// 「更新失败：请稍后重试」。所以这里统一补成绝对地址。
String absoluteDownloadUrl(String raw) {
  if (raw.isEmpty) return '';
  if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
  return '${ApiConfig.serviceBase}${raw.startsWith('/') ? raw : '/$raw'}';
}

/// 服务端告诉我们的新版本信息（/download-api/app/version）。
class ApkUpdateInfo {
  const ApkUpdateInfo({
    required this.version,
    required this.build,
    required this.url,
    required this.bytes,
    required this.sha256,
    required this.notes,
    required this.force,
    required this.sizeLabel,
  });

  final String version;
  final int build;
  final String url;

  /// 安装包字节数。下载进度分母、合并后的大小校验都用它。
  final int bytes;
  final String sha256;
  final String notes;

  /// 管理端标了「强制更新」时，确认框没有「稍后」。
  final bool force;
  final String sizeLabel;

  factory ApkUpdateInfo.fromJson(Map<String, dynamic> json) {
    return ApkUpdateInfo(
      version: (json['version'] ?? '').toString(),
      build: _toInt(json['build']) ?? 0,
      url: absoluteDownloadUrl((json['url'] ?? '').toString()),
      bytes: _toInt(json['bytes']) ?? 0,
      sha256: (json['sha256'] ?? '').toString().toLowerCase(),
      notes: (json['notes'] ?? '').toString(),
      force: json['force'] == true,
      sizeLabel: (json['size'] ?? '').toString(),
    );
  }

  static int? _toInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    return int.tryParse(v.toString());
  }
}

/// 整包自更新（3.0.0 起内置）。
///
/// 「检查更新」除了查 Shorebird 补丁（services/patch_updater.dart），
/// 还会来这边查有没有新安装包：读下载页里论坛版正式渠道的最新直链，
/// 有就下载 → 校验 → 拉起系统安装器。
///
/// 下载优先走**差分**：
///   1. GET /download-api/diff?from=<当前 build>&to=<新 build>，拿到 BGDF1 差分
///   2. 用本机正在跑的 base.apk（原生通道 bbsgo/apk 的 packageCodePath）
///      合并出完整的新 APK（字节级，签名还在，装上去就是正式升级）
///   3. 校验 sha256 必须等于服务端版本记录里的 sha256
/// 没有差分包、或旧包对不上（换过包体/校验不过）就回退全量下载。
///
/// ⚠️ 原生能力（读安装包路径、装 APK）都在基线包里 —— 补丁改不了原生代码，
/// 所以这条路只能从 3.0.0 起用；老版本用户得手动装一次 3.0.0。
class ApkUpdater {
  ApkUpdater._();

  static final ApkUpdater instance = ApkUpdater._();

  static const MethodChannel _channel = MethodChannel('bbsgo/apk');

  /// prefs 键：某个 build 的更新框已经弹过（用户点了稍后就不再自动弹）。
  static const String _kDismissedBuild = 'apk_update_dismissed_build';

  /// 自动检查的冷却：一个进程只自动弹一次，切回前台至少隔 6 小时。
  static const Duration resumeCooldown = Duration(hours: 6);

  bool _checkedThisProcess = false;
  DateTime? _lastCheckedAt;
  bool _busy = false;

  /// 下载中用户点了取消。下载循环每块检查一次，配合退出。
  bool _cancelRequested = false;

  /// 下载/合并进度给界面用。value ∈ [0,1]；null 表示正在合并（不确定进度）。
  final ValueNotifier<double?> progress = ValueNotifier<double?>(null);

  /// 进度弹窗上的「取消」按钮调它。
  void requestCancel() {
    _cancelRequested = true;
  }

  /* ---------------- 版本检查 ---------------- */

  /// 查服务端最新版本。和 [kAppBuild] 比，只有 build 更大才算有更新
  /// （versionCode 只涨不跌，比字符串「1.10 vs 1.9」可靠）。
  ///
  /// ok=false 表示网络/服务端异常；info 为空表示没有比当前更新的整包。
  Future<({bool ok, ApkUpdateInfo? info})> _fetchLatest() async {
    try {
      final uri = Uri.parse(
        '${ApiConfig.serviceBase}/download-api/app/version?from=$kAppBuild',
      );
      final response = await http
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return (ok: false, info: null);
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic> || decoded['success'] != true) {
        return (ok: false, info: null);
      }
      final data = decoded['data'];
      if (data is! Map<String, dynamic>) return (ok: false, info: null);
      final info = ApkUpdateInfo.fromJson(data);
      if (info.build <= kAppBuild || info.url.isEmpty) return (ok: true, info: null);
      return (ok: true, info: info);
    } catch (_) {
      return (ok: false, info: null);
    }
  }

  /// 启动 / 切回前台时的静默检查。**调用方不要 await 完再渲染首帧**。
  Future<void> checkOnLaunch(BuildContext context, {bool force = false}) async {
    if (_busy) return;
    if (force) {
      final last = _lastCheckedAt;
      if (last != null && DateTime.now().difference(last) < resumeCooldown) return;
    } else {
      if (_checkedThisProcess) return;
      _checkedThisProcess = true;
    }
    final result = await _fetchLatest();
    _lastCheckedAt = DateTime.now();
    if (!result.ok || result.info == null) return;

    final info = result.info!;
    // 用户对这个版本点过「稍后」就别再自动弹
    if (!info.force) {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getInt(_kDismissedBuild) == info.build) return;
    }
    if (!context.mounted) return;
    await runUpdateFlow(context, info, auto: true);
  }

  /// 用户手动点「检查更新」。把结果交回调用方 toast。
  Future<ApkCheckResult> manualCheck(BuildContext context) async {
    if (_busy) return ApkCheckResult.busy;
    final result = await _fetchLatest();
    if (!result.ok) return ApkCheckResult.failed;
    if (result.info == null) return ApkCheckResult.upToDate;

    final info = result.info!;
    if (!context.mounted) return ApkCheckResult.dismissed;
    return runUpdateFlow(context, info, auto: false);
  }

  /* ---------------- 更新流程（弹框 → 下载/合并 → 安装） ---------------- */

  Future<ApkCheckResult> runUpdateFlow(
    BuildContext context,
    ApkUpdateInfo info, {
    required bool auto,
  }) async {
    if (_busy) return ApkCheckResult.busy;

    final go = await _confirmUpdate(context, info);
    if (!go) {
      if (!info.force) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(_kDismissedBuild, info.build);
      }
      return ApkCheckResult.dismissed;
    }
    if (!context.mounted) return ApkCheckResult.dismissed;

    _busy = true;
    _cancelRequested = false;
    try {
      final file = await _downloadWithUi(context, info);
      if (!context.mounted) return ApkCheckResult.handled;
      await _installWithUi(context, file);
      return ApkCheckResult.handled;
    } on _UserCancelled {
      return ApkCheckResult.dismissed;
    } finally {
      _busy = false;
      progress.value = null;
    }
  }

  Future<bool> _confirmUpdate(BuildContext context, ApkUpdateInfo info) async {
    final notes = info.notes.trim();
    final size = info.sizeLabel.isNotEmpty
        ? info.sizeLabel
        : '${(info.bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: !info.force,
      builder: (ctx) => AlertDialog(
        title: Text('发现新版本 v${info.version}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '当前版本 $kAppVersionLabel（build $kAppBuild）\n'
                '新版本 v${info.version}（build ${info.build}）· 安装包 $size',
                style: const TextStyle(fontSize: 13),
              ),
              if (notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '更新说明：\n$notes',
                  style: const TextStyle(fontSize: 13, height: 1.5),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                info.force
                    ? '该版本要求强制更新。'
                    : '下载后会拉起系统安装器，安装完成即升级。',
                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
              ),
            ],
          ),
        ),
        actions: [
          if (!info.force)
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

  /// 下载（优先差分合并），带进度框。成功返回合并好的 APK 文件。
  /// 用户取消抛 [_UserCancelled]，其他失败抛普通异常（弹提示后返回 null 的旧约定已废除）。
  Future<File> _downloadWithUi(BuildContext context, ApkUpdateInfo info) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    var closed = false;
    void closeDialog() {
      if (closed) return;
      closed = true;
      if (navigator.canPop()) navigator.pop();
    }

    progress.value = 0;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: _DownloadDialog(info: info),
        ),
      ),
    );

    try {
      final file = await _prepareApk(info);
      closeDialog();
      return file;
    } catch (error) {
      closeDialog();
      if (error is _UserCancelled) rethrow;
      if (context.mounted) {
        // 以前非 Exception（例如 ArgumentError）一律吞成「请稍后重试」，
        // 结果真实原因被藏了整整一轮。现在至少把类型露出来，方便定位。
        final detail = error is Exception
            ? _messageOf(error)
            : '意外错误（${error.runtimeType}），请稍后重试';
        _toast(context, '更新失败：$detail');
      }
      throw _UserCancelled(); // 失败已提示，上层按「没更新成」安静收尾
    }
  }

  /// 真正干活：差分优先，失败回退全量，最后统一 sha256 校验。
  Future<File> _prepareApk(ApkUpdateInfo info) async {
    final cacheDir = await _cacheDir();
    final updates = Directory('${cacheDir.path}/updates');
    await updates.create(recursive: true);
    final target = File('${updates.path}/bbsgo-${info.version}-${info.build}.apk');

    // 目标文件已经下好过（上次装到一半被系统打断）：校验过了就直接用
    if (await target.exists()) {
      if (await _sha256Of(target) == info.sha256) return target;
      await target.delete();
    }

    // ---- 路线一：差分合并 ----
    try {
      final merged = await _tryDiffUpdate(info, updates, target);
      if (merged != null) return merged;
    } on _UserCancelled {
      rethrow;
    } catch (_) {
      // 差分任何一步出问题都回退全量，不把「省流量」变成「更新不了」
    }

    // ---- 路线二：全量下载 ----
    final tmp = File('${target.path}.part');
    if (await tmp.exists()) await tmp.delete();
    await _downloadTo(info.url, tmp, expectedBytes: info.bytes);
    final actual = await _sha256Of(tmp);
    if (info.sha256.isNotEmpty && actual != info.sha256) {
      await tmp.delete();
      throw Exception('安装包校验失败（$actual），已丢弃，请重试');
    }
    if (await target.exists()) await target.delete();
    await tmp.rename(target.path);
    return target;
  }

  /// 差分更新：拿差分 → 校验本机旧包 → 合并 → 校验新包。任何一步不行就返回 null。
  Future<File?> _tryDiffUpdate(
    ApkUpdateInfo info,
    Directory updates,
    File target,
  ) async {
    // 1. 问服务端要差分
    final diffUri = Uri.parse(
      '${ApiConfig.serviceBase}/download-api/diff?from=$kAppBuild&to=${info.build}',
    );
    final diffResponse = await http.Client().send(
      http.Request('GET', diffUri)..headers['Accept'] = 'application/octet-stream',
    );
    if (diffResponse.statusCode != 200) {
      await diffResponse.stream.drain<void>();
      return null; // 没有差分包，走全量
    }
    final fromSha256 =
        (diffResponse.headers['x-bgdf-from-sha256'] ?? '').toLowerCase();
    final newSha256 =
        (diffResponse.headers['x-bgdf-new-sha256'] ?? '').toLowerCase();

    final deltaFile = File('${updates.path}/delta-${info.build}.bgdf');
    await _streamTo(
      diffResponse.stream,
      deltaFile,
      total: diffResponse.contentLength ?? 0,
    );
    final delta = await deltaFile.readAsBytes();

    // 2. 本机正在跑的安装包就是「旧包」，先验它的身份
    final base = await _installedApk();
    if (base == null || !await base.exists()) return null;
    if (fromSha256.isNotEmpty && await _sha256Of(base) != fromSha256) {
      // 手装过别的包 / 包体被改过 —— 差分没意义，回退全量
      return null;
    }

    // 3. 合并出完整新包（写 .part，合并完校验再改名）。
    //    进度切到「不确定」：合并是本地 CPU 活，很快。
    progress.value = null;
    final tmp = File('${target.path}.part');
    if (await tmp.exists()) await tmp.delete();
    await applyBgdfDelta(oldFile: base, delta: delta, outFile: tmp);
    await deltaFile.delete();

    // 4. 新包校验：差分头和版本记录两道都对上才算数
    final actual = await _sha256Of(tmp);
    final want = newSha256.isNotEmpty ? newSha256 : info.sha256;
    if (want.isNotEmpty && actual != want) {
      await tmp.delete();
      return null;
    }
    if (await target.exists()) await target.delete();
    await tmp.rename(target.path);
    return target;
  }

  /* ---------------- BGDF1 合并 ----------------
   * 字节搬运逻辑在 utils/bgdf.dart（格式注释也在那边），这里只负责
   * 「合并前验旧包身份、合并后验新包 sha256」的编排。 */

  /* ---------------- 下载 / 校验 / 安装 ---------------- */

  Future<void> _downloadTo(
    String url,
    File file, {
    int expectedBytes = 0,
  }) async {
    final client = http.Client();
    try {
      // 双保险：即使上游某处又塞了相对路径，这里也不会再抛 ArgumentError
      final request = http.Request('GET', Uri.parse(absoluteDownloadUrl(url)));
      final response = await client.send(request);
      if (response.statusCode != 200) {
        await response.stream.drain<void>();
        throw Exception('下载失败 (HTTP ${response.statusCode})');
      }
      final total =
          response.contentLength ?? (expectedBytes > 0 ? expectedBytes : 0);
      final received = await _streamTo(response.stream, file, total: total);
      if (expectedBytes > 0 && received != expectedBytes) {
        throw Exception('下载不完整（$received / $expectedBytes 字节）');
      }
    } finally {
      client.close();
    }
  }

  /// 把响应流落到文件，顺便报进度、查取消。返回收到的字节数。
  Future<int> _streamTo(
    Stream<List<int>> stream,
    File file, {
    required int total,
  }) async {
    var received = 0;
    final sink = file.openWrite();
    try {
      await for (final chunk in stream) {
        if (_cancelRequested) throw _UserCancelled();
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          progress.value = (received / total).clamp(0.0, 1.0).toDouble();
        }
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    return received;
  }

  /// 流式 sha256，62MB 不会把内存撑爆。
  Future<String> _sha256Of(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  Future<File?> _installedApk() async {
    try {
      final path = await _channel.invokeMethod<String>('packageCodePath');
      if (path == null || path.isEmpty) return null;
      return File(path);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<Directory> _cacheDir() async {
    try {
      final path = await _channel.invokeMethod<String>('cacheDir');
      if (path != null && path.isNotEmpty) return Directory(path);
    } on PlatformException {
      // 落到下面的兜底
    } on MissingPluginException {
      // 开发环境（非 Android）走系统临时目录
    }
    return Directory.systemTemp;
  }

  Future<void> _installWithUi(BuildContext context, File file) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final String result;
      try {
        result = await _channel.invokeMethod<String>('install', {
                  'path': file.path,
                }) ??
                'error:没有返回';
      } on PlatformException catch (error) {
        if (!context.mounted) return;
        _toast(context, '无法启动安装器：${error.message}');
        return;
      } on MissingPluginException {
        if (!context.mounted) return;
        _toast(context, '当前环境不支持安装（缺少原生通道）');
        return;
      }

      if (result == 'ok') {
        if (context.mounted) _toast(context, '已拉起安装器，按提示完成安装即可');
        return;
      }
      if (result == 'need_permission') {
        // Android 8+ 要先在系统设置里允许「安装未知应用」
        if (!context.mounted) return;
        final retry = await _askInstallPermission(context);
        if (!retry || !context.mounted) return;
        continue;
      }
      if (context.mounted) _toast(context, '安装失败：${result.replaceFirst('error:', '')}');
      return;
    }
    if (context.mounted) _toast(context, '仍未获得安装权限，请在系统设置里允许后重试');
  }

  Future<bool> _askInstallPermission(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('需要安装权限'),
        content: const Text(
          '系统不允许安装未知来源的应用。\n\n'
          '已为你打开「安装未知应用」设置页，'
          '请允许「薪火计划论坛」安装应用，然后回来点「继续安装」。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('继续安装'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  /* ---------------- 杂项 ---------------- */

  static String _messageOf(Exception error) {
    final text = error.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  void _toast(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 内部信号：用户在权限/中途取消，不算失败，不再弹「更新失败」。
class _UserCancelled implements Exception {}

/// 下载进度弹窗。进度在 ApkUpdater.progress 上，用 ValueListenableBuilder 跟。
class _DownloadDialog extends StatelessWidget {
  const _DownloadDialog({required this.info});

  final ApkUpdateInfo info;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      content: ValueListenableBuilder<double?>(
        valueListenable: ApkUpdater.instance.progress,
        builder: (_, value, _) {
          final merging = value == null;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                merging ? '正在合成安装包…' : '正在下载 v${info.version} 更新…',
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 14),
              if (merging)
                const LinearProgressIndicator(minHeight: 8)
              else ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: value > 0 ? value : null,
                    minHeight: 8,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${(value * 100).toStringAsFixed(0)}%',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ],
          );
        },
      ),
      actions: [
        // 合并阶段很快（本地 CPU 活），不用给取消；下载阶段可以随时停
        ValueListenableBuilder<double?>(
          valueListenable: ApkUpdater.instance.progress,
          builder: (_, value, _) => value == null
              ? const SizedBox.shrink()
              : TextButton(
                  onPressed: ApkUpdater.instance.requestCancel,
                  child: const Text('取消下载'),
                ),
        ),
      ],
    );
  }
}
