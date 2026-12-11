import 'package:flutter/material.dart';

import '../api/endpoints.dart';
import '../api/contract_api.dart';
import '../models/category.dart';
import '../models/topic.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/feed_view.dart';
import '../widgets/headline_feed.dart';
import '../widgets/home_banner.dart';
import 'category_topics_page.dart';
import 'contract_page.dart';
import 'download_center_page.dart';
import 'topic_compose_page.dart';
import 'topic_detail_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.onOpenCategories});

  final VoidCallback onOpenCategories;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Category> _categories = const [];
  String _selected = '';
  int _feedVersion = 0;

  /// 0 = 头条（默认），1 = 最新。进首页先看头条，时间流是第二个页签。
  int _tab = 0;

  /// 公告专区：只在首页展示公告分区的最新几条。
  Category? _announcementCategory;
  List<Topic> _announcements = const [];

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
      if (!mounted || !data.enabled || !data.isMember || data.pending.isEmpty) return;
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
      final announcement = list.where((c) => c.isAnnouncement).toList();
      if (announcement.isNotEmpty) {
        await _loadAnnouncements(announcement.first);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _categories = const []);
    }
  }

  Future<void> _loadAnnouncements(Category category) async {
    try {
      final page = await ForumApi.topics(categoryId: category.id);
      if (!mounted) return;
      setState(() {
        _announcementCategory = category;
        _announcements = page.items.take(3).toList();
      });
    } catch (_) {
      // 公告区块是锦上添花，加载失败不打扰首页
    }
  }

  Future<void> _openAnnouncements() async {
    final category = _announcementCategory;
    if (category == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) =>
            CategoryTopicsPage(category: category, showCompose: false),
      ),
    );
    if (mounted) await _loadAnnouncements(category);
  }

  void _openAnnouncementTopic(Topic topic) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => TopicDetailPage(topicId: topic.id),
      ),
    );
  }

  Future<void> _openCompose() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (context) => const TopicComposePage()),
    );
    if (created == true && mounted) {
      await _refreshAll();
    }
  }

  Category? _findAnnouncementCategory() {
    for (final category in _categories) {
      if (category.isAnnouncement) return category;
    }
    return null;
  }

  /// 刷新信息流和公告区块（管理员刚发的公告要能立刻出现）。
  Future<void> _refreshAll() async {
    if (!mounted) return;
    setState(() => _feedVersion++);
    final category = _announcementCategory ?? _findAnnouncementCategory();
    if (category != null) await _loadAnnouncements(category);
  }

  Future<void> _openDownloadCenter() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const DownloadCenterPage()),
    );
  }

  /// 跟着信息流一起滚的顶部内容。
  ///
  /// 头条页不显示分区 chips：榜单是全站热度的结果，和分区筛选没关系。
  Widget _buildHeader(AppPalette palette, {required bool withChips}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HomeTabs(
          index: _tab,
          palette: palette,
          onChanged: (index) => setState(() => _tab = index),
        ),
        _AnnouncementBlock(
          topics: _announcements,
          onOpenAll: _openAnnouncements,
          onOpenTopic: _openAnnouncementTopic,
        ),
        const HomeBannerCarousel(),
        _DownloadBanner(onTap: _openDownloadCenter),
        if (withChips)
          _CategoryChips(
            categories: _categories,
            selected: _selected,
            onSelected: (value) => setState(() => _selected = value),
            onOpenAll: widget.onOpenCategories,
          ),
        const SizedBox(height: 4),
      ],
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 6, 8),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: palette.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.forum_rounded,
                      color: Colors.white,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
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
                        Text(
                          '和大家一起聊聊',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: palette.text3,
                          ),
                        ),
                      ],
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
            ),
            Expanded(
              child: _tab == 0
                  ? HeadlineFeedView(
                      key: ValueKey<String>('headline-$_feedVersion'),
                      header: _buildHeader(palette, withChips: false),
                    )
                  : TopicFeed(
                      key: ValueKey<String>('feed-$_selected-$_feedVersion'),
                      categoryId: _selected.isEmpty ? null : _selected,
                      // 首页用双列瀑布流：图文混排、高度随内容错落。
                      // 分区页仍然用单列，那里是「按分类浏览」，列表更合适。
                      masonry: true,
                      // 公告、活动横幅、分区标签跟着信息流一起滚，
                      // 避免整个上半屏被固定内容占满、只剩一条缝能滑。
                      header: _buildHeader(palette, withChips: true),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 首页「下载中心」醒目横幅。
///
/// 放在标题栏下方、分区 chips 上方，用品牌渐变 + 大图标做成通栏卡片，
/// 和下载中心页顶部主视觉同一套配色。图标只用 3.0.0 基线已有的两个，
/// 否则补丁会因为 MaterialIcons 字体子集变化被 Shorebird 拒绝。
class _DownloadBanner extends StatelessWidget {
  const _DownloadBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [palette.primary, AppColors.primaryDark],
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: [
                // 右上角淡色装饰圆，让卡片不那么平
                Positioned(
                  right: -18,
                  top: -26,
                  child: Container(
                    width: 96,
                    height: 96,
                    decoration: const BoxDecoration(
                      color: Color(0x18FFFFFF),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 13,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: const Color(0x33FFFFFF),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.inventory_2_outlined,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: const [
                            Text(
                              '下载中心',
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              '最新客户端 · 内测版本 一键获取',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Color(0xE6FFFFFF),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x33FFFFFF),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'NEW',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white,
                        size: 21,
                      ),
                    ],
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

/// 头条 / 最新 的一级切换。
///
/// 进首页默认停在头条：头条是服务端按点赞 / 浏览热度自动算出来的榜单，
/// 时间流退到第二个页签，但入口仍然一眼可见。
class _HomeTabs extends StatelessWidget {
  const _HomeTabs({
    required this.index,
    required this.palette,
    required this.onChanged,
  });

  final int index;
  final AppPalette palette;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Row(
        children: [
          _button(0, '头条', Icons.local_fire_department_rounded),
          const SizedBox(width: 8),
          _button(1, '最新', Icons.forum_rounded),
        ],
      ),
    );
  }

  Widget _button(int i, String label, IconData icon) {
    final active = index == i;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => onChanged(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
          decoration: BoxDecoration(
            color: active ? palette.primary : palette.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? Colors.transparent : palette.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: active ? Colors.white : palette.text2),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? Colors.white : palette.text2,
                ),
              ),
            ],
          ),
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
      height: 42,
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
                    vertical: 7,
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
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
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

/// 首页公告专区：只拉公告分区的最新 3 条，点「更多」进完整列表。
///
/// 公告分区只有管理员能发帖（发帖页置灰 + 服务端代理硬拦），
/// 所以这个区块天然就是「管理员公告专区」。
class _AnnouncementBlock extends StatelessWidget {
  const _AnnouncementBlock({
    required this.topics,
    required this.onOpenAll,
    required this.onOpenTopic,
  });

  final List<Topic> topics;
  final VoidCallback onOpenAll;
  final ValueChanged<Topic> onOpenTopic;

  @override
  Widget build(BuildContext context) {
    if (topics.isEmpty) return const SizedBox.shrink();
    final palette = AppPalette.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.line, width: 0.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              onTap: onOpenAll,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 11, 8, 9),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: palette.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '公告',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: palette.text,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '更多',
                      style: TextStyle(fontSize: 12, color: palette.text3),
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
            Divider(height: 0.5, color: palette.line),
            for (var i = 0; i < topics.length; i++) ...[
              InkWell(
                onTap: () => onOpenTopic(topics[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          color: palette.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          topics[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: palette.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        timeAgo(topics[i].createTime),
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.text3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (i < topics.length - 1)
                Divider(
                  height: 0.5,
                  color: palette.line,
                  indent: 26,
                  endIndent: 14,
                ),
            ],
            const SizedBox(height: 2),
          ],
        ),
      ),
    );
  }
}
