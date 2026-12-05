import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../api/config.dart';

/// Windows 客户端补丁。
///
/// 单文件启动器会把程序解压到 `%LOCALAPPDATA%\XinHuoForum\app`，
/// 并设置 `XINHUO_ROOT` / `XINHUO_APP_DIR` / `XINHUO_LAUNCHER`。
///
/// 这里只负责三件事：
///   1. 读服务端 manifest，判断有没有新补丁
///   2. 下载 zip 并校验 sha256
///   3. 放进 `pending\patch.zip`，提示用户重启
///
/// 真正覆盖 `data/` 由启动器在下次启动前完成，因为运行中的
/// `app.so` 被系统锁定，不能在进程内替换。
class WinPatchService {
  WinPatchService._();

  static final WinPatchService instance = WinPatchService._();

  static const String _manifestPath = '/download-api/win-patch/manifest.json';

  bool get supported => Platform.isWindows;

  String get _root {
    final env = Platform.environment['XINHUO_ROOT'];
    if (env != null && env.isNotEmpty) {
      return env;
    }
    final local = Platform.environment['LOCALAPPDATA'] ?? '';
    return '$local\\XinHuoForum';
  }

  String get _pendingDir => '$_root\\pending';

  /// 当前已生效的补丁级别（启动器应用补丁时写入）。0 表示还没打过补丁。
  int get currentLevel {
    if (!supported) return 0;
    return int.tryParse(_readText('$_root\\applied-level.txt')) ?? 0;
  }

  String _readText(String path) {
    try {
      final file = File(path);
      return file.existsSync() ? file.readAsStringSync().trim() : '';
    } catch (_) {
      return '';
    }
  }

  /// 启动时静默检查一次。没有补丁、断网、校验失败都不打扰用户。
  Future<void> checkOnLaunch(BuildContext context) async {
    if (!supported) return;
    final version = await _check();
    if (version == null || version.isEmpty || !context.mounted) return;
    _showRestart(context, version);
  }

  /// 手动「检查更新」：无论结果如何都给一次反馈。
  Future<void> checkManually(BuildContext context) async {
    final version = await _check();
    if (!context.mounted) return;
    if (version == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('检查更新失败，请稍后再试')),
      );
      return;
    }
    if (version.isEmpty) {
      final level = currentLevel;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(level > 0 ? '当前已是最新版本（L$level）' : '当前已是最新版本'),
        ),
      );
      return;
    }
    _showRestart(context, version);
  }

  void _showRestart(BuildContext context, String version) {
    final level = int.tryParse(_readText('$_pendingDir\\level.txt')) ?? 0;
    final levelLabel = level > 0 ? '（L$level）' : '';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('新补丁 $version$levelLabel 已下载，重启后生效'),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(label: '立即重启', onPressed: _restart),
      ),
    );
  }

  /// 返回 null = 检查/下载失败；'' = 已是最新；其它 = 已下载待重启的版本。
  Future<String?> _check() async {
    if (!supported) return '';

    // 已经下载过、等重启的补丁，直接提示。
    if (File('$_pendingDir\\patch.zip').existsSync()) {
      final pending = _readText('$_pendingDir\\version.txt');
      return pending.isEmpty ? '' : pending;
    }

    Map<String, dynamic> manifest;
    try {
      final res = await http
          .get(Uri.parse('${ApiConfig.serviceBase}$_manifestPath'))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      manifest = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }

    final version = (manifest['version'] ?? '').toString();
    final url = (manifest['url'] ?? '').toString();
    final sha = (manifest['sha256'] ?? '').toString();
    if (version.isEmpty || url.isEmpty || sha.isEmpty) return null;

    final applied = _readText('$_root\\applied.txt');
    if (version == applied) return '';

    final level = int.tryParse((manifest['level'] ?? '').toString()) ?? 0;
    final ok = await _download(url, sha, version, level);
    return ok ? version : null;
  }

  Future<bool> _download(
      String url, String sha, String version, int level) async {
    try {
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 120));
      if (res.statusCode != 200) return false;

      final actual = sha256.convert(res.bodyBytes).toString();
      if (actual != sha.toLowerCase()) return false;

      Directory(_pendingDir).createSync(recursive: true);
      File('$_pendingDir\\patch.zip').writeAsBytesSync(res.bodyBytes);
      File('$_pendingDir\\version.txt').writeAsStringSync(version);
      File('$_pendingDir\\level.txt').writeAsStringSync('$level');
      return true;
    } catch (_) {
      return false;
    }
  }

  void _restart() {
    final launcher = Platform.environment['XINHUO_LAUNCHER'] ?? '';
    if (launcher.isNotEmpty && File(launcher).existsSync()) {
      Process.start(launcher, const [], mode: ProcessStartMode.detached);
    }
    exit(0);
  }
}
