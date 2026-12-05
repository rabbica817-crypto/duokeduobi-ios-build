import 'dart:async';
import 'dart:io' show exit;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'api/client.dart';
import 'api/config.dart';
import 'api/friend_api.dart';
import 'api/testserver_api.dart';
import 'api/token_store.dart';
import 'services/presence_reporter.dart';
import 'pages/login_page.dart';
import 'pages/root_shell.dart';
import 'state/app_theme_controller.dart';
import 'state/session.dart';
import 'theme/festival_theme.dart';
import 'widgets/snow_overlay.dart';
import 'widgets/watermark_overlay.dart';

/// 全局导航 key：ApiClient 的越权回调（40301）要在这里弹窗跳转。
final GlobalKey<NavigatorState> bbsgoNavigatorKey = GlobalKey<NavigatorState>();

bool _testDeniedShown = false;
bool _loginShown = false;
bool _loginExpiredShown = false;
bool _whitelistChecking = false;

/// 非白名单 / 非测试包访问测试服数据时的统一处理：
/// 登录后再校验；没有权限就弹窗，点「知道了」直接退出应用。
void _handleTestAccessDenied() {
  final context = bbsgoNavigatorKey.currentContext;
  if (context == null || _testDeniedShown) return;
  if (!Session.instance.isLoggedIn) {
    // 未登录不判断权限，先去登录。
    final nav = bbsgoNavigatorKey.currentState;
    if (nav != null && !_loginShown) {
      _loginShown = true;
      nav
          .push<bool>(MaterialPageRoute(builder: (_) => const LoginPage()))
          .whenComplete(() => _loginShown = false);
    }
    return;
  }
  _testDeniedShown = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('需要测试服权限'),
      content: const Text('当前账号不在测试服白名单里，请联系管理员添加后再进入。'),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(ctx).pop();
            exit(0);
          },
          child: const Text('知道了'),
        ),
      ],
    ),
  ).whenComplete(() => _testDeniedShown = false);
}

/// 登录过期（401）的全局提示：同一时间只弹一次。
/// 登录成功后登录页会自行 pop，自然回到原页面，原页面输入内容不受影响。
void _handleLoginExpired() {
  final context = bbsgoNavigatorKey.currentContext;
  // 启动早期导航树可能还没建好，context 为空时直接跳过，避免崩溃。
  if (context == null || _loginExpiredShown) return;
  _loginExpiredShown = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      content: const Text(ApiClient.unauthorizedMessage),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(ctx).pop();
            final nav = bbsgoNavigatorKey.currentState;
            if (nav == null) return;
            // 只压入登录页，不重建当前页面，返回后输入框内容还在。
            nav.push<bool>(
              MaterialPageRoute(builder: (_) => const LoginPage()),
            );
          },
          child: const Text('去登录'),
        ),
      ],
    ),
  ).whenComplete(() => _loginExpiredShown = false);
}

/// 登录后校验一次测试服白名单；无权限直接走退出弹窗。
Future<void> _enforceTestWhitelist() async {
  if (!ApiConfig.testMode) return;
  if (!Session.instance.isLoggedIn) return;
  if (_whitelistChecking) return;
  _whitelistChecking = true;
  try {
    final me = await TestServerApi.me();
    if (!me.whitelisted && !me.isAdmin) {
      _handleTestAccessDenied();
    } else {
      PresenceReporter.start();
    }
  } catch (_) {
    // 网络问题不误伤，下一次进入再校验
  } finally {
    _whitelistChecking = false;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 先把本地 token 读进内存，再起界面。
  // 否则首页/商城等会在 token 恢复前发请求，服务端拿不到用户，
  // 测试服就会误判成「没有白名单」。
  await TokenStore.load();
  ApiClient.onTestAccessDenied = _handleTestAccessDenied;
  ApiClient.onSessionExpired = _handleLoginExpired;

  // 预加载液态玻璃的 shader 字节码到内存。
  //
  // 必须在 runApp 之前做：这些 shader 要参与第一帧的栅格化，
  // 不预热的话首屏会明显卡一下（尤其是底部导航栏）。
  // 这一步只是把磁盘上的字节读进 RAM，不碰 GPU，所以很快。
  await LiquidGlassWidgets.initialize();

  // Android 15（targetSdk 35）默认强制 edge-to-edge，这里显式声明，
  // 全屏沉浸 + 透明系统栏，由各页面的 SafeArea 处理安全区。
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  // 手机锁定竖屏；平板（iPad / 安卓平板）允许横竖屏，布局复用桌面版。
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final dpr = view.devicePixelRatio;
  final logical = dpr > 0 ? view.physicalSize / dpr : Size.zero;
  final tablet = logical.shortestSide >= 600;
  await SystemChrome.setPreferredOrientations(
    tablet
        ? const [
            DeviceOrientation.portraitUp,
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]
        : const [DeviceOrientation.portraitUp],
  );

  // 先起界面，登录态在后台恢复（网络慢时不至于卡在启动页）。
  // 恢复登录后立刻校验测试服白名单：没权限才弹窗，未登录不弹。
  unawaited(Session.instance.init().then((_) => _enforceTestWhitelist()));

  // 主题：先读本地 SharedPreferences，再从服务端同步解锁列表
  unawaited(AppThemeController.instance.loadLocal());
  // 登录后再同步解锁列表（不知道 Session init 什么时候结束，放后面）
  Session.instance.addListener(() {
    if (Session.instance.isLoggedIn) {
      AppThemeController.instance.syncFromServer();
      unawaited(_enforceTestWhitelist());
    } else {
      PresenceReporter.stop();
    }
  });

  // 好友功能的远程开关。默认关闭 → 界面上没有任何入口；
  // 后续补丁可以改这里的默认值或从服务端下发，从而把入口放出来。
  unawaited(FriendFeature.load());
  // 启动时向服务端问一次「开了没有」，把结果缓存到本地。
  // 这样补丁改了服务端开关，下次启动就生效，不需要发新包。
  unawaited(FriendFeature.syncFromServer());

  // 全局暗水印配置（默认关闭，由服务端开关 + 版本门槛决定是否显示）。
  unawaited(WatermarkController.instance.load());

  // 用 LiquidGlassWidgets 包住整个 App，让玻璃组件能读到主题的明暗。
  //
  // brightnessResolver 必须传 Theme.maybeBrightnessOf：
  // 不传的话玻璃会去读系统亮度，用户在 App 里手动切深浅色时玻璃不跟随，
  // 会出现「页面变浅了、导航栏还是深色」的割裂。
  runApp(
    LiquidGlassWidgets.wrap(
      brightnessResolver: Theme.maybeBrightnessOf,
      child: const BbsgoApp(),
    ),
  );
}

class BbsgoApp extends StatefulWidget {
  const BbsgoApp({super.key});

  @override
  State<BbsgoApp> createState() => _BbsgoAppState();
}

class _BbsgoAppState extends State<BbsgoApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppThemeController.instance.addListener(_onThemeChange);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppThemeController.instance.removeListener(_onThemeChange);
    super.dispose();
  }

  /// 切回前台时重算一次节日主题：跨天/到节日当天能立刻生效，不用重启。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() {});
      // 管理员可能在后台刚把我们加进/移出白名单，回前台重新校验一次。
      unawaited(_enforceTestWhitelist());
    }
  }

  void _onThemeChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tc = AppThemeController.instance;
    return MaterialApp(
      title: '薪火计划论坛',
      debugShowCheckedModeBanner: false,
      navigatorKey: bbsgoNavigatorKey,
      theme: tc.buildLight(),
      darkTheme: tc.buildDark(),
      themeMode: ThemeMode.system,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // 液态玻璃组件是 Material-free 的，页面里如果没有 Material 祖先，
      // 文字会没有默认样式、Ink 效果也会丢。加一层透明 Material 兜底。
      builder: (context, child) {
        Widget content = Material(
          type: MaterialType.transparency,
          child: child ?? const SizedBox.shrink(),
        );
        final festival = resolveFestival(DateTime.now());
        if (festival != null) {
          // 公祭日整站灰度：连图片一起压灰，包在最外层。
          if (festival.grayscale) {
            content = ColorFiltered(
              colorFilter: const ColorFilter.matrix(_grayscaleMatrix),
              child: content,
            );
          }
          // 大雪：最上层叠一层飘雪，IgnorePointer 不挡操作。
          if (festival.snow) {
            content = Stack(children: [content, const SnowOverlay()]);
          }
        }
        // 暗水印永远压在最上层，不拦截任何手势。
        return Stack(
          children: [
            content,
            const Positioned.fill(child: WatermarkOverlay()),
          ],
        );
      },
      home: const RootShell(),
    );
  }
}

/// 全站灰度矩阵（公祭日）：按亮度权重把 RGB 压成同一灰度，Alpha 保持 1。
const List<double> _grayscaleMatrix = <double>[
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
];
