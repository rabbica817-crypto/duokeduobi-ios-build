import 'package:flutter/material.dart';

import '../api/contract_api.dart';
import '../api/endpoints.dart';
import '../models/category.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/avatar.dart';
import '../widgets/feed_view.dart';
import '../widgets/headline_feed.dart';
import '../widgets/home_banner.dart';
import 'activity_hall_page.dart';
import 'beta_page.dart';
import 'contract_page.dart';
import 'download_center_page.dart';
import 'login_page.dart';
import 'topic_compose_page.dart';
import 'user_profile_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.onOpenCategories,
    this.onOpenMessages,
    this.messageUnread = 0,
  });

  final VoidCallback onOpenCategories;

  /// 顶部消息入口：切到世界频道（私信 + 好友申请都在那里）。
  final VoidCallback? onOpenMessages;

  /// 未读消息数，>0 时消息入口显示红点。
  final int messageUnread;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Category> _categories = const [];
  String _selected = '';
  int _feedVersion = 0;

  /// 0 = 头条（默认），1 = 最新，2 = 公告（有公告分区时才出现）。
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _loadCategories();
    _maybePromptContract();
  }

  /// 未签保密协议时，每次打开 App 提醒一次（本次运行只弹一次，签完不再弹）。
  ///
  /// 真正的「待签」判定在服务端：只有开关打开、在名单内、还有未签模板才返回。
  /// 这里失败一律静默，不能因为提醒接口挂了让首页起不来。
  Future<void> _maybePromptContract() async {
    if (ContractPage.promptShown) return;
    try {
      final data = await ContractApi.bootstrap();
      if (!mounted || !data.enabled || !data.isMember || data.pending.isEmpty) {
        return;
      }
      ContractPage.promptShown = true;
      final template = data.pending.first;
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('内部保密协议待签署'),
          content: Text(
            '你有一份《${template.title}》待签署（v${template.version}）。\n\n'
            '签署对象为参与 8.8.8 版本测试的用户，签署后会生成带手写签名的 PDF 留证。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('稍后'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('去签署'),
            ),
          ],
        ),
      );
      if (go == true && mounted) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (context) => const ContractPage()),
        );
      }
    } catch (_) {
      // 提醒只是锦上添花，加载失败不影响首页
    }
  }

  Future<void> _loadCategories() async {
    try {
      final list = await ForumApi.categories();
      if (!mounted) return;
      setState(() => _categories = list);
    } catch (_) {
      if (!mounted) return;
      setState(() => _categories = const []);
    }
  }

  Category? get _announcementCategory {
    for (final category in _categories) {
      if (category.isAnnouncement) return category;
    }
    return null;
  }

  Future<void> _openCompose() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (context) => const TopicComposePage()),
    );
    if (created == true && mounted) {
      await _refreshAll();
    }
  }

  /// 刷新信息流（管理员刚发的公告要能立刻出现）。
  Future<void> _refreshAll() async {
    if (!mounted) return;
    setState(() => _feedVersion++);
    await _loadCategories();
  }

  Future<void> _openDownloadCenter() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const DownloadCenterPage()),
    );
  }

  Future<void> _openActivity() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const ActivityHallPage()),
    );
  }

  Future<void> _openBeta() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const BetaPage()),
    );
  }

  void _openProfile() {
    final user = Session.instance.user;
    if (user == null) {
      Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (context) => const LoginPage()),
      );
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => UserProfilePage(
          userId: user.id,
          nickname: user.displayName,
          avatar: user.avatar,
        ),
      ),
    );
  }

  Widget _buildTopBar(AppPalette palette) {
    final user = Session.instance.user;
    final name = user?.displayName ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 6, 4),
      child: Row(
        children: [
          GestureDetector(
            onTap: _openProfile,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: palette.line),
              ),
              child: UserAvatar(
                url: user?.avatar ?? '',
                name: name.isEmpty ? '薪' : name,
                size: 34,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '薪火计划论坛',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: palette.text,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '和大家聊聊今天的新鲜事',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: palette.text3),
                ),
              ],
            ),
          ),
          if (widget.onOpenMessages != null)
            IconButton(
              onPressed: widget.onOpenMessages,
              tooltip: '消息',
              icon: Badge(
                isLabelVisible: widget.messageUnread > 0,
                label: Text(
                  widget.messageUnread > 99 ? '99+' : '${widget.messageUnread}',
                ),
                child: Icon(
                  // 基线字体里没有 mail / chat 图标，用通知铃代替消息入口
                  Icons.notifications_none_rounded,
                  size: 22,
                  color: palette.text2,
                ),
              ),
            ),
          IconButton(
            onPressed: _refreshAll,
            icon: const Icon(Icons.refresh_rounded, size: 21),
            color: palette.text2,
            tooltip: '刷新',
          ),
        ],
      ),
    );
  }

  /// 头条 / 最新 / 公告：文字页签 + 下划线，右边 ≡ 进全部分区。
  Widget _buildChannelTabs(AppPalette palette) {
    final labels = <String>[
      '头条',
      '最新',
      if (_announcementCategory != null) '公告',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 4, 0),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            _channelTab(i, labels[i], palette),
          const Spacer(),
          IconButton(
            onPressed: widget.onOpenCategories,
            tooltip: '全部分区',
            icon: Icon(Icons.menu, size: 21, color: palette.text2),
          ),
        ],
      ),
    );
  }

  Widget _channelTab(int index, String label, AppPalette palette) {
    final active = _tab == index;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => _tab = index),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 150),
              style: TextStyle(
                fontSize: active ? 17 : 15,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? palette.primary : palette.text2,
                height: 1.25,
              ),
              child: Text(label),
            ),
            const SizedBox(height: 5),
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 3,
              width: active ? 20 : 0,
              decoration: BoxDecoration(
                color: palette.primary,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 跟着信息流一起滚的顶部内容。
  ///
  /// 头部只留四块：横幅、圆形入口、分区胶囊、留白。
  /// 原来横在中间的「下载中心」大横幅收进了圆形入口，避免首页第一屏
  /// 全被推广卡片占满，信息流能更早露出来。
  Widget _buildHeader(AppPalette palette, {required bool withChips}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        const HomeBannerCarousel(),
        const SizedBox(height: 10),
        _QuickEntryGrid(
          headlineActive: _tab == 0,
          onOpenHeadline: () => setState(() => _tab = 0),
          onOpenDownload: _openDownloadCenter,
          onOpenActivity: _openActivity,
          onOpenBeta: _openBeta,
          onOpenCategories: widget.onOpenCategories,
        ),
        const SizedBox(height: 12),
        if (withChips)
          _CategoryChips(
            categories: _categories,
            selected: _selected,
            onSelected: (value) => setState(() {
              _selected = value;
              _tab = 1;
            }),
            onOpenAll: widget.onOpenCategories,
          ),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _buildFeed(AppPalette palette) {
    final header = _buildHeader(palette, withChips: _tab != 2);

    if (_tab == 2) {
      final announcement = _announcementCategory;
      if (announcement != null) {
        return TopicFeed(
          key: ValueKey<String>('announce-$_feedVersion'),
          categoryId: announcement.id,
          header: header,
          showRangeBar: false,
          showReplyHint: true,
          emptyTitle: '暂无公告',
          emptyDescription: '管理员发布公告后会出现在这里',
        );
      }
    }

    if (_tab == 0) {
      return HeadlineFeedView(
        key: ValueKey<String>('headline-$_feedVersion'),
        header: header,
        topPadding: 2,
      );
    }

    return TopicFeed(
      key: ValueKey<String>('feed-$_selected-$_feedVersion'),
      categoryId: _selected.isEmpty ? null : _selected,
      // 新版首页走单列大卡片：同样的宽度能装下更多正文和更大的图，
      // 间距也比原来的瀑布流更松。
      header: header,
      showRangeBar: false,
      showReplyHint: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return AppScaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _openCompose,
        backgroundColor: palette.primary,
        foregroundColor: Colors.white,
        tooltip: '发帖',
        child: const Icon(Icons.mode_comment_outlined, size: 22),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(palette),
            _buildChannelTabs(palette),
            Expanded(child: _buildFeed(palette)),
          ],
        ),
      ),
    );
  }
}

/// 圆形入口宫格：头条榜 / 下载中心 / 活动 / 众测 / 分区。
///
/// 只用基线字体里已有的图标；每个入口都对应一个真实页面，
/// 不做只有样子的假入口。
class _QuickEntryGrid extends StatelessWidget {
  const _QuickEntryGrid({
    required this.headlineActive,
    required this.onOpenHeadline,
    required this.onOpenDownload,
    required this.onOpenActivity,
    required this.onOpenBeta,
    required this.onOpenCategories,
  });

  final bool headlineActive;
  final VoidCallback onOpenHeadline;
  final VoidCallback onOpenDownload;
  final VoidCallback onOpenActivity;
  final VoidCallback onOpenBeta;
  final VoidCallback onOpenCategories;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Expanded(
                child: _QuickEntry(
                  icon: Icons.local_fire_department_rounded,
                  label: '头条榜',
                  colors: const [Color(0xFFFF8A4C), Color(0xFFFF3D71)],
                  active: headlineActive,
                  onTap: onOpenHeadline,
                ),
              ),
              Expanded(
                child: _QuickEntry(
                  icon: Icons.inventory_2_outlined,
                  label: '下载中心',
                  colors: const [Color(0xFF5B9CFF), Color(0xFF3D6EFF)],
                  onTap: onOpenDownload,
                ),
              ),
              Expanded(
                child: _QuickEntry(
                  icon: Icons.calendar_today_rounded,
                  label: '活动',
                  colors: const [Color(0xFFFFB15C), Color(0xFFFF7A45)],
                  onTap: onOpenActivity,
                ),
              ),
              Expanded(
                child: _QuickEntry(
                  icon: Icons.sports_esports_outlined,
                  label: '众测',
                  colors: const [Color(0xFF3ED6AC), Color(0xFF12A886)],
                  onTap: onOpenBeta,
                ),
              ),
              Expanded(
                child: _QuickEntry(
                  icon: Icons.category_outlined,
                  label: '分区',
                  colors: const [Color(0xFF8C8CF7), Color(0xFF6868E8)],
                  onTap: onOpenCategories,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickEntry extends StatelessWidget {
  const _QuickEntry({
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final List<Color> colors;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors,
                ),
              ),
              child: Icon(icon, color: Colors.white, size: 23),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: palette.text2,
              ),
            ),
            const SizedBox(height: 5),
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 2.5,
              width: active ? 16 : 0,
              decoration: BoxDecoration(
                color: palette.primary,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryChips extends StatelessWidget {
  const _CategoryChips({
    required this.categories,
    required this.selected,
    required this.onSelected,
    required this.onOpenAll,
  });

  final List<Category> categories;
  final String selected;
  final ValueChanged<String> onSelected;
  final VoidCallback onOpenAll;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _Chip(
            label: '全部',
            active: selected.isEmpty,
            onTap: () => onSelected(''),
          ),
          for (final category in categories)
            _Chip(
              label: category.name,
              active: selected == category.id,
              onTap: () => onSelected(category.id),
            ),
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onOpenAll,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Text(
                        '全部分区',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.text2,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: palette.text3,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.active, required this.onTap});

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: active ? palette.primary : palette.surface,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active ? Colors.transparent : palette.line,
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? Colors.white : palette.text2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
