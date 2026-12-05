import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/android_version.dart';
import '../theme/app_theme.dart';
import '../utils/form_factor.dart';

/// 统一处理 edge-to-edge 下状态栏 / 导航栏图标的明暗。
///
/// 同时兜住 Android 14 的可预测式返回 bug：
/// 那个系统版本上触发返回手势后整个界面会失去响应。这里在
/// Android < 15 时给每页包一层 PopScope，把返回统一走
/// `Navigator.maybePop()`，不让系统去做手势预测。
class AppScaffold extends StatelessWidget {
  const AppScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.bottomNavigationBar,
    this.backgroundColor,
    this.resizeToAvoidBottomInset,
    this.floatingActionButton,
    this.fullWidth = false,
    this.backCompat = true,
  });

  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? bottomNavigationBar;
  final Color? backgroundColor;
  final bool? resizeToAvoidBottomInset;
  final Widget? floatingActionButton;

  /// 桌面端是否占满整宽。
  ///
  /// 默认在 Windows 上把内容收窄到 1000px 居中，避免正文横跨整屏；
  /// 管理后台、合同签名等需要大画布的页面传 true。
  final bool fullWidth;

  /// 是否启用 Android < 15 的预测返回兼容层。
  ///
  /// 根页面（RootShell）自己要接管返回键（切 Tab / 再按退出），
  /// 传 false 避免兼容层抢先 `SystemNavigator.pop()` 直接退出 App。
  final bool backCompat;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = AppPalette.of(context);
    final overlay = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );

    // 宽屏（Windows / 平板）把内容收窄居中：正文/表单不再横跨整屏。
    // 手机保持原样，避免影响已有的全宽布局。
    final wide = useDesktopLayout(context);
    Widget content = body;
    if (!fullWidth && wide) {
      content = Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: SizedBox(
            width: double.infinity,
            height: double.infinity,
            child: body,
          ),
        ),
      );
    }

    Widget scaffold = Scaffold(
      backgroundColor: backgroundColor ?? palette.bg,
      appBar: appBar,
      body: content,
      bottomNavigationBar: bottomNavigationBar,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      floatingActionButton: floatingActionButton,
    );

    // Android < 15：把返回收进 Dart 层，绕开系统的预测返回。
    //
    // 为什么要包这一层：那个 bug 的表现是「返回手势之后点击全无响应」，
    // 说明系统在半途就把触摸事件截走了，之后没还给 Flutter。
    // 用 PopScope(canPop: false) 把返回的决策权拿回来，自己调 maybePop，
    // 系统就不需要参与手势预测。
    //
    // 这只是缓解——真正关掉预测返回必须改 AndroidManifest，
    // 那要发整包。见 knowledge-base/25。
    if (backCompat && shouldAvoidPredictiveBack) {
      scaffold = PopScope<Object?>(
        // canPop: false 只是「不让系统直接 pop」，不是「禁止返回」；
        // onPopInvokedWithResult 里我们自己调 maybePop，行为不变。
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          final nav = Navigator.of(context);
          if (nav.canPop()) {
            nav.pop(result);
          } else {
            // 已经在根页面，交给系统处理（回到桌面 / 切后台）
            SystemNavigator.pop();
          }
        },
        child: scaffold,
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: scaffold,
    );
  }
}

/// 底部安全区（手势条）高度：滚动列表末尾统一加上这个，避免最后一项被盖住。
double bottomSafeInset(BuildContext context) {
  return MediaQuery.viewPaddingOf(context).bottom;
}

/// 顶部安全区（刘海 / 挖孔），不硬编码状态栏高度。
double topSafeInset(BuildContext context) {
  return MediaQuery.paddingOf(context).top;
}
