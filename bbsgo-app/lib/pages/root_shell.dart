import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../services/apk_updater.dart';
import '../services/notice_watcher.dart';
import '../services/oppo_push_service.dart';
import '../services/patch_updater.dart';
import '../services/reward_claimer.dart';
import '../services/win_patch_service.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../utils/form_factor.dart';
import '../widgets/app_scaffold.dart';
import 'categories_page.dart';
import 'friend_page.dart';
import 'home_page.dart';
import 'me_page.dart';
import 'shop_page.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> with WidgetsBindingObserver {
  int _index = 0;

  final GlobalKey<ShopPageState> _shopKey = GlobalKey<ShopPageState>();
  final GlobalKey<MePageState> _meKey = GlobalKey<MePageState>();

  /// 未读角标位：后续接入消息接口后改成状态字段即可，0 表示不显示。
  static const int _unread = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 登录态一变就试一次礼包：启动时 main 里已经在恢复登录，
    // 恢复完 notifyListeners 会把这里叫醒，不用额外轮询。
    Session.instance.addListener(_onSessionChanged);
    // 首帧之后再问权限：启动瞬间弹系统框会盖住开屏，体验很差
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _setupNotifications();
      _claimReward();
      // 补丁自检：先读出当前补丁号（纯本地、极快），再去网络查有没有新的。
      // 两个都不能 await，否则网络慢就会卡在开屏页。
      PatchUpdater.instance.refreshCurrentPatch();
      unawaited(_checkUpdatesOnLaunch());
    });
  }

  @override
  void dispose() {
    Session.instance.removeListener(_onSessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onSessionChanged() {
    if (Session.instance.isLoggedIn) _claimReward();
  }

  /// 静默领取热更新礼包；真发到账了才弹提示，失败由 RewardClaimer 自己安排重试。
  Future<void> _claimReward({bool force = false}) async {
    if (!mounted) return;
    final outcome = await RewardClaimer.maybeClaim(force: force);
    if (!mounted || outcome.status != RewardStatus.granted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '🎁 热更新礼包 +${outcome.points} 积分，当前余额 ${outcome.balance}',
        ),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: '去商城',
          onPressed: () => _select(2),
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 切回前台就查一次众测通知；不再问权限（问过一次了）
      NoticeWatcher.check();
      // 上次因为断网没领到的话，这里补一次（内部有冷却，不会真去打接口）
      _claimReward();
      // 更新轮询：整包 + 补丁，内部各有冷却，不会每次切前台都去敲网络。
      unawaited(_checkUpdatesOnLaunch(force: true));
    }
  }

  /// 更新检查的统一入口：**整包在前、补丁在后**。
  ///
  /// 两者的提示框都可能弹，串行走才不会出现两个 AlertDialog 叠在一起；
  /// 整包有更新时用户走完安装流程，补丁（旧版本的小修小补）查了也没意义，
  /// 但这里不刻意跳过 —— 弹框都是「有才弹」，没有更新时这段是纯静默。
  Future<void> _checkUpdatesOnLaunch({bool force = false}) async {
    // Windows 没有 APK / Shorebird，走单文件启动器的补丁机制。
    if (Platform.isWindows) {
      await WinPatchService.instance.checkOnLaunch(context);
      return;
    }
    await ApkUpdater.instance.checkOnLaunch(context, force: force);
    if (!mounted) return;
    await PatchUpdater.instance.checkOnLaunch(context, force: force);
  }

  Future<void> _setupNotifications() async {
    await NoticeWatcher.ensurePermissionAsked();
    // 登录态在 main 里已经在后台恢复了，这里最多等 3 秒；
    // 不等的话首个请求没带 token，会白拿一个 401
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (!Session.instance.ready && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    await NoticeWatcher.check();

    // OPPO 推送：注册并把 regId 上报服务端。
    //
    // 和上面的本地轮询是两条独立的路：
    //   - 轮询：App 开着才有效
    //   - 推送：App 关着也能收到（OPPO 系统通道投递）
    //
    // 失败静默：非 OPPO 设备、没装推送服务、包名不匹配都可能失败，
    // 不能因此影响 App 其它功能。
    unawaited(OppoPushService.start());
  }

  void _select(int index) {
    if (index == _index) {
      if (index == 2) _shopKey.currentState?.reload();
      if (index == 3) _meKey.currentState?.reload();
      return;
    }
    setState(() => _index = index);
    if (index == 2) _shopKey.currentState?.reload();
    if (index == 3) _meKey.currentState?.reload();
  }

  /// 主页里的「分区」入口。底部第二个标签是世界频道，
  /// 所以分区改成打开一个独立页面。
  void _openCategories() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const CategoriesPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    final pages = IndexedStack(
      index: _index,
      children: [
        HomePage(onOpenCategories: _openCategories),
        // 第二个标签：世界频道（世界 + 私信 + 好友 + 申请）。
        // 分区入口在主页里，点开是独立的分区页。
        const FriendPage(withWorld: true, embedded: true),
        ShopPage(key: _shopKey),
        MePage(key: _meKey, onOpenShop: () => _select(2)),
      ],
    );

    // 宽屏（Windows / 平板）：左侧固定导航 + 内容区居中收窄，
    // 和桌面版保持一致。手机继续用悬浮玻璃底栏。
    final wide = useDesktopLayout(context);
    if (wide) {
      return AppScaffold(
        fullWidth: true,
        body: SafeArea(
          child: Row(
            children: [
              _DesktopSideNav(
                index: _index,
                unread: _unread,
                palette: palette,
                onSelect: _select,
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1200),
                    child: SizedBox(
                      width: double.infinity,
                      height: double.infinity,
                      child: pages,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return AppScaffold(
      body: pages,
      // 底部导航做成悬浮的液态玻璃胶囊。
      //
      // 规范里玻璃只给「悬浮的导航与控制层」，这正是它的用武之地：
      // 内容从下面滚过去，玻璃边缘把背景微微弯折，一眼能看出是浮在上面的。
      //
      // 用 GlassTabBar 而不是 NavigationBar + BackdropFilter 自己糊：
      // 自带共享 backdrop 采集（GlassBackdropGroup），多个按钮只读一次背景，
      // 比每个按钮各套一层 BackdropFilter 省一半 GPU。
      bottomNavigationBar: _GlassNavBar(
        index: _index,
        unread: _unread,
        palette: palette,
        onSelect: _select,
      ),
    );
  }
}

/// Windows 左侧固定导航。
///
/// 桌面端不适合手机底部胶囊：屏幕宽，鼠标从底边移到导航很累，
/// 所以改成常见的「左侧栏 + 右侧内容」布局。
class _DesktopSideNav extends StatelessWidget {
  const _DesktopSideNav({
    required this.index,
    required this.unread,
    required this.palette,
    required this.onSelect,
  });

  final int index;
  final int unread;
  final AppPalette palette;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(right: BorderSide(color: palette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
            child: Row(
              children: [
                Icon(
                  Icons.local_fire_department_rounded,
                  color: palette.primary,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Text(
                  '薪火计划',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: palette.text,
                  ),
                ),
              ],
            ),
          ),
          _DesktopNavItem(
            icon: Icons.home_outlined,
            label: '首页',
            selected: index == 0,
            palette: palette,
            onTap: () => onSelect(0),
          ),
          _DesktopNavItem(
            icon: Icons.forum_outlined,
            label: '世界频道',
            selected: index == 1,
            palette: palette,
            onTap: () => onSelect(1),
          ),
          _DesktopNavItem(
            icon: Icons.storefront_outlined,
            label: '商城',
            selected: index == 2,
            palette: palette,
            onTap: () => onSelect(2),
          ),
          _DesktopNavItem(
            icon: Icons.person_outline_rounded,
            label: '我的',
            selected: index == 3,
            palette: palette,
            badge: unread,
            onTap: () => onSelect(3),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            child: Text(
              'Windows 桌面版',
              style: TextStyle(fontSize: 12, color: palette.text3),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopNavItem extends StatelessWidget {
  const _DesktopNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final AppPalette palette;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Material(
        color: selected ? palette.primarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: selected ? palette.primary : palette.text2,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? palette.primary : palette.text,
                    ),
                  ),
                ),
                if (badge > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: palette.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badge > 99 ? '99+' : '$badge',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 悬浮玻璃底栏。
///
/// 单独抽出来是因为它要同时满足三件事：
///   1. 玻璃材质（GlassTabBar）
///   2. 安全区留白（底下有手势条，不能贴边）
///   3. 「我的」标签带未读数角标
///
/// 图标全部复用基线里已有的，**不要换成新图标**——
/// 新图标会让 MaterialIcons 字体从 7096 字节变大，补丁直接发不出去。
class _GlassNavBar extends StatelessWidget {
  const _GlassNavBar({
    required this.index,
    required this.unread,
    required this.palette,
    required this.onSelect,
  });

  final int index;
  final int unread;
  final AppPalette palette;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Padding(
      // 左右留 12、底部留出手势条 + 8，让胶囊真正「浮」起来
      padding: EdgeInsets.fromLTRB(12, 0, 12, bottomInset > 0 ? bottomInset : 10),
      child: GlassTabBar.bottom(
        selectedIndex: index,
        onTabSelected: onSelect,
        tabs: [
          const GlassTab(icon: Icon(Icons.home_outlined), label: '首页'),
          const GlassTab(
            icon: Icon(Icons.forum_outlined),
            label: '世界频道',
          ),
          const GlassTab(icon: Icon(Icons.storefront_outlined), label: '商城'),
          GlassTab(
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text(unread > 99 ? '99+' : '$unread'),
              child: const Icon(Icons.person_outline_rounded),
            ),
            label: '我的',
          ),
        ],
      ),
    );
  }
}
