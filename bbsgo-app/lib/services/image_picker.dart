import 'dart:io';

import 'package:flutter/services.dart';

/// 图片选择（走原生通道 `bbsgo/image`，见 MainActivity.kt）。
///
/// 为什么自己写通道而不用 image_picker：
/// 加插件要动 Gradle 和 GeneratedPluginRegistrant，而本项目的 AGP 9.1.0
/// 与 Flutter 要求的版本有差异，每加一个插件都要多验一轮；
/// 我们只需要「选一张图 → 拿到本地路径」这一件事，原生 20 行就够。
///
/// 原生侧用 ACTION_GET_CONTENT + image/*，Android 13+ 会走系统照片选择器，
/// 不需要申请 READ_MEDIA_IMAGES，也就没有额外权限弹窗。
class ImagePickerService {
  ImagePickerService._();

  static const MethodChannel _channel = MethodChannel('bbsgo/image');

  /// 拉起系统图片选择器，返回本地文件路径；用户取消或失败返回 null。
  ///
  /// 返回的路径在应用缓存目录（cacheDir/picked/），上传完可以不管，
  /// 系统空间紧张时会自动清理。
  static Future<String?> pick() async {
    try {
      final path = await _channel.invokeMethod<String>('pick');
      if (path == null || path.isEmpty) return null;
      final file = File(path);
      if (!await file.exists()) return null;
      return path;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      // 老版本 App（没有这条通道）或非 Android 平台
      return null;
    }
  }

  /// 清掉缓存目录里的历史图片。
  static Future<void> clear() async {
    try {
      await _channel.invokeMethod<bool>('clear');
    } catch (_) {
      // 清理失败无所谓，系统也会回收缓存
    }
  }

  /// 读文件大小，用来做「单张不超过 10MB」这类校验。
  static Future<int> sizeOf(String path) async {
    try {
      return await File(path).length();
    } catch (_) {
      return 0;
    }
  }
}
