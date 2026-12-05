import 'dart:io';

import 'package:flutter/foundation.dart';

/// Android 版本判定，用来规避「可预测式返回」在旧系统上的恶性 bug。
///
/// ────────────────────────────────────────────────────────────
/// 背景
/// ────────────────────────────────────────────────────────────
/// AndroidManifest.xml 里开了：
///
///     android:enableOnBackInvokedCallback="true"
///
/// 这是启用「可预测式返回」（Predictive Back）的开关。它本来只在
/// Android 13+ 生效，但实测在 **Android 14** 上会出现恶性 bug：
/// 触发一次返回手势后，**整个界面点击全部无响应**——像是手势竞技场
/// 被卡死，触摸事件再也进不来。
///
/// Android 15 上同样配置却是正常的。
///
/// ────────────────────────────────────────────────────────────
/// 这个文件能做什么、不能做什么
/// ────────────────────────────────────────────────────────────
/// **不能**：关掉系统级的可预测返回。那个开关编在原生层
/// （AndroidManifest → classes.dex / resources.arsc），
/// Shorebird 补丁只替换 libapp.so（Dart 代码），改不了 Manifest。
///
/// **能**：在 Dart 层识别出「这是 Android < 15」，
/// 然后：
///   1. 不注册任何预测返回相关的监听
///   2. 页面返回统一走 maybePop（不参与手势预测）
///   3. 把手势识别收紧，避免半途的返回手势把竞技场卡住
///
/// 如果 Dart 层绕不开（bug 在引擎内部），最终仍需发整包把
/// Manifest 里的开关关掉。见 knowledge-base/25。

/// 是否应该规避可预测式返回。
///
/// 判定逻辑：
///   - 非 Android → false（iOS 没有这个概念）
///   - Android API < 35（Android 15）→ true（需要规避）
///   - Android 15+ → false（实测正常）
///
/// 为什么按 API level 而不是版本号字符串：
///   `Platform.operatingSystemVersion` 的格式不稳定，不同厂商 ROM
///   返回的内容可能不一样（有的带编译号，有的带厂商后缀）。
///   解析 "Android 14 (API 34)" 里的数字比解析 "14" 更可靠。
bool get shouldAvoidPredictiveBack {
  if (kIsWeb) return false;
  if (!Platform.isAndroid) return false;

  final api = androidApiLevel;
  if (api == null) {
    // 解析不出来时保守处理：按「需要规避」对待。
    // 宁可少一个返回动画，也不要用户点不动界面。
    return true;
  }
  return api < 35;
}

/// 从 `Platform.operatingSystemVersion` 里解析 Android API level。
///
/// 典型返回值：
///   "Android 14 (API 34)"
///   "Android 15 (API 35)"
///   "Android 13 (API 33)"
///
/// 有些 ROM 会返回 "Android 14 (API 34) (build ...)"，所以用正则找
/// `API <数字>` 而不是按位置切分。
///
/// 返回 null 表示解析不出来。
int? get androidApiLevel {
  if (kIsWeb || !Platform.isAndroid) return null;

  final raw = Platform.operatingSystemVersion;

  // 优先找 "(API 34)" 这种最可靠的形式
  final m = RegExp(r'API[ _]?(\d{1,3})', caseSensitive: false).firstMatch(raw);
  if (m != null) {
    final n = int.tryParse(m.group(1) ?? '');
    if (n != null && n >= 21 && n <= 99) return n;
  }

  // 退回找 "Android 14" 里的主版本号，换算成 API level
  final v = RegExp(r'Android\s+(\d{1,2})', caseSensitive: false).firstMatch(raw);
  if (v != null) {
    final major = int.tryParse(v.group(1) ?? '');
    if (major != null) return _apiFromAndroidMajor(major);
  }

  return null;
}

/// Android 主版本号 → API level。
///
/// 只覆盖我们可能遇到的版本。更老的不关心（App 最低支持 21）。
int? _apiFromAndroidMajor(int major) {
  switch (major) {
    case 5:
      return 21;
    case 6:
      return 23;
    case 7:
      return 24;
    case 8:
      return 26;
    case 9:
      return 28;
    case 10:
      return 29;
    case 11:
      return 30;
    case 12:
      return 31;
    case 13:
      return 33;
    case 14:
      return 34;
    case 15:
      return 35;
    case 16:
      return 36;
    default:
      // 未来的版本按「更新」处理，不规避
      return major > 16 ? 35 + (major - 15) : null;
  }
}

/// 给调试和日志用的一行描述。
String get androidVersionLabel {
  if (kIsWeb) return 'web';
  if (!Platform.isAndroid) return Platform.operatingSystem;
  final api = androidApiLevel;
  return api == null
      ? 'Android (未知版本: ${Platform.operatingSystemVersion})'
      : 'Android API $api';
}
