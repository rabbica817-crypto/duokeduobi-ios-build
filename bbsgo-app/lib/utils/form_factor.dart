import 'dart:io';

import 'package:flutter/widgets.dart';

/// 是否使用桌面版（Windows）布局。
///
/// - Windows：始终使用；
/// - iPad / 安卓平板：最短边 >= 600dp 时复用同一套宽屏布局（左侧导航、
///   内容收窄居中），方便横屏使用；
/// - 手机：不触发，保持现有手机界面。
bool useDesktopLayout(BuildContext context) {
  if (Platform.isWindows) return true;
  return MediaQuery.sizeOf(context).shortestSide >= 600;
}

/// 按逻辑尺寸判断是否平板（启动阶段拿不到 BuildContext 时使用）。
bool isTabletSize(Size logicalSize) => logicalSize.shortestSide >= 600;
