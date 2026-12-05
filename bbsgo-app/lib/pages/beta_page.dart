import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../api/testserver_api.dart';
import '../models/beta.dart';
import '../models/testserver.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/avatar.dart';
import '../widgets/state_views.dart';
import 'beta_detail_page.dart';
import 'beta_notices_page.dart';
import 'beta_submit_page.dart';
import 'test_zone_page.dart';

/// 众测平台：反馈列表 + 阶段筛选 + 我的反馈 + 通知 + 提交入口。
///
/// 数据来自 /beta-api/*，与网页版众测平台共用一套后端。
class BetaPage extends StatefulWidget {
  const BetaPage({super.key});

  @override
  State<BetaPage> createState() => _BetaPageState();
}

class _BetaPageState extends State<BetaPage> {
  BetaMeta _meta = BetaMeta.empty;
  BetaStats? _stats;
  bool _enabled = true;

  String _stage = '';
  String _projectId = '';
  bool _mine = false;
  List<BetaProject> _projects = const [];

  final List<BetaItemBrief> _items = [];
  int _cursor = 0;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  /// 测试专区（仅测试服构建 + 白名单可见）
  TsMe? _ts;
  int _tab = 0;

  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels >
          _scroll.position.maxScrollExtent - 320) {
        _loadMore();
      }
    });
    Session.instance.addListener(_onSessionChanged);
    _bootstrap();
    _loadTestServer();
  }

  /// 登录 / 退出后重新拉一次测试专区身份：管理员刚加白名单时不用重启 App。
  void _onSessionChanged() {
    if (!mounted) return;
    _loadTestServer();
  }

  Future<void> _loadTestServer() async {
    if (!ApiConfig.testMode) return;
    try {
      final me = await TestServerApi.me();
      if (!mounted) return;
      setState(() {
        _ts = me;
        if (!me.whitelisted) {
          _tab = 0;
        } else if (_tab == 2 && !_bar2Ready(me)) {
          _tab = 1;
        }
      });
    } catch (_) {
      // 测试专区拿不到就不显示，不影响正式众测
    }
  }

  /// 后台配置了第三个栏、且绑定的项目还在，才显示第三个 tab
  bool _bar2Ready(TsMe me) =>
      me.bar2Text.isNotEmpty &&
      me.bar2ProjectId.isNotEmpty &&
      me.projects.any((p) => p.id == me.bar2ProjectId);

  bool get _showTestTab =>
      ApiConfig.testMode && _ts != null && _ts!.whitelisted;

  @override
  void dispose() {
    Session.instance.removeListener(_onSessionChanged);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      final data = await BetaApi.bootstrap();
      if (!mounted) return;
      setState(() {
        _meta = data.meta;
        _stats = data.stats;
        _enabled = data.enabled;
        _projects = data.projects;
      });
    } catch (_) {
      // 启动数据失败不阻塞列表：meta 拿不到就用空映射兜底
    }
    await _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
      _items.clear();
      _cursor = 0;
      _hasMore = false;
    });
    await _fetch();
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    await _fetch();
    if (mounted) setState(() => _loadingMore = false);
  }

  Future<void> _fetch() async {
    try {
      final page = await BetaApi.list(
        stage: _stage,
        projectId: _projectId,
        mine: _mine,
        cursor: _cursor,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _cursor = page.cursor;
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '反馈列表加载失败，请稍后重试';
      });
    }
  }

  Future<void> _openDetail(String id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => BetaDetailPage(itemId: id)),
    );
  }

  Future<void> _openSubmit() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => BetaSubmitPage(
          projects: _projects,
          initialProjectId: _projectId,
        ),
      ),
    );
    if (mounted) await _reload();
  }

  Future<void> _openNotices() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const BetaNoticesPage()),
    );
    if (mounted) await _bootstrap();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final showTest = _showTestTab;
    final bar2Ready = showTest && _bar2Ready(_ts!);
    final onTestTab = showTest && _tab == 1;
    final onBar2 = bar2Ready && _tab == 2;
    final title = onTestTab
        ? _ts!.barText
        : onBar2
            ? _ts!.bar2Text
            : '众测平台';
    return AppScaffold(
      appBar: AppBar(
        title: Text(title),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
        actions: [
          IconButton(
            onPressed: _openNotices,
            icon: Badge(
              isLabelVisible: (_stats?.unread ?? 0) > 0,
              label: Text('${_stats?.unread ?? 0}'),
              child: const Icon(Icons.notifications_none_rounded, size: 22),
            ),
            tooltip: '通知',
          ),
        ],
      ),
      floatingActionButton: _enabled && !onTestTab && !onBar2
          ? FloatingActionButton.extended(
              onPressed: _openSubmit,
              backgroundColor: palette.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.mode_comment_outlined, size: 20),
              label: const Text('提交反馈'),
            )
          : null,
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (showTest)
              _TestTabBar(
                labels: [
                  '众测平台',
                  _ts!.barText,
                  if (bar2Ready) _ts!.bar2Text,
                ],
                index: _tab,
                onChanged: (value) => setState(() => _tab = value),
              ),
            Expanded(
              child: onTestTab
                  ? TestZonePage(
                      me: _ts!,
                      onOpenProject: (projectId) {
                        setState(() {
                          _tab = 0;
                          _projectId = projectId;
                        });
                        _reload();
                      },
                    )
                  : onBar2
                      ? TestZonePage(
                          me: _ts!,
                          pinnedProjectId: _ts!.bar2ProjectId,
                          onOpenProject: (_) {},
                        )
                      : Column(
                      children: [
                        if (_stats != null) _StatsBar(stats: _stats!),
                        if (_projects.length > 1)
                          _ProjectBar(
                            projects: _projects,
                            selected: _projectId,
                            onSelect: (value) {
                              setState(() => _projectId = value);
                              _reload();
                            },
                          ),
                        _FilterBar(
                          stages: _meta.stages,
                          stage: _stage,
                          mine: _mine,
                          onStage: (value) {
                            setState(() => _stage = value);
                            _reload();
                          },
                          onMine: (value) {
                            setState(() => _mine = value);
                            _reload();
                          },
                        ),
                        Expanded(child: _buildList(palette)),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList(AppPalette palette) {
    if (_loading && _items.isEmpty) {
      return const LoadingRow(text: '正在加载反馈');
    }
    if (_error != null && _items.isEmpty) {
      return ErrorState(message: _error!, onRetry: _reload);
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _reload,
        color: palette.primary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 60),
            EmptyState(
              icon: Icons.inventory_2_outlined,
              title: _mine ? '你还没有提交过反馈' : '还没有反馈',
              description: _enabled
                  ? '发现 bug 或有建议？点右下角提交'
                  : '众测平台暂停收反馈，稍后再来看看',
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _reload,
      color: palette.primary,
      child: ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        itemCount: _items.length + (_hasMore ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index >= _items.length) {
            return const LoadingRow(text: '加载更多');
          }
          final item = _items[index];
          return _BetaCard(
            item: item,
            meta: _meta,
            onTap: () => _openDetail(item.id),
          );
        },
      ),
    );
  }
}

class _StatsBar extends StatelessWidget {
  const _StatsBar({required this.stats});

  final BetaStats stats;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Row(
        children: [
          _StatCell(label: '全部', value: stats.total),
          _StatCell(label: '处理中', value: stats.open),
          _StatCell(label: '已处理', value: stats.done),
          _StatCell(label: '我的', value: stats.mine),
        ],
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              '$value',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: palette.text,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              label,
              style: TextStyle(fontSize: 11, color: palette.text3),
            ),
          ],
        ),
      ),
    );
  }
}

/// 项目筛选条：全部 + 各个可见项目（私有项目带锁标识）。
class _ProjectBar extends StatelessWidget {
  const _ProjectBar({
    required this.projects,
    required this.selected,
    required this.onSelect,
  });

  final List<BetaProject> projects;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        children: [
          _FilterChip(
            label: '全部项目',
            active: selected.isEmpty,
            onTap: () => onSelect(''),
          ),
          for (final p in projects)
            _FilterChip(
              label: p.isPrivate ? '🔒 ${p.name}' : p.name,
              active: selected == p.id,
              onTap: () => onSelect(p.id),
            ),
        ],
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.stages,
    required this.stage,
    required this.mine,
    required this.onStage,
    required this.onMine,
  });

  final List<BetaStage> stages;
  final String stage;
  final bool mine;
  final ValueChanged<String> onStage;
  final ValueChanged<bool> onMine;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: [
          _FilterChip(
            label: '全部',
            active: stage.isEmpty && !mine,
            onTap: () {
              onStage('');
              onMine(false);
            },
          ),
          for (final s in stages)
            _FilterChip(
              label: '${s.emoji} ${s.name}',
              active: stage == s.key && !mine,
              onTap: () {
                onStage(s.key);
                onMine(false);
              },
            ),
          _FilterChip(
            label: '我的反馈',
            active: mine,
            onTap: () => onMine(true),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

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
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active ? Colors.transparent : palette.line,
              ),
            ),
            child: Text(
              label,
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

class _BetaCard extends StatelessWidget {
  const _BetaCard({required this.item, required this.meta, required this.onTap});

  final BetaItemBrief item;
  final BetaMeta meta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final stage = meta.stageOf(item.stage);
    final level = meta.levelOf(item.level);

    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UserAvatar(url: item.avatar, name: item.nickname, size: 30),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: palette.text,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${item.projectName} · ${item.nickname} · ${timeAgo(item.updateTime)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: palette.text3),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _Badge(
                    text: '${stage.emoji} ${stage.name}',
                    color: palette.text2,
                    soft: palette.surface2,
                  ),
                  if (item.isWithdrawn) ...[
                    const SizedBox(width: 6),
                    _Badge(
                      text: '已撤回',
                      color: AppColors.warn,
                      soft: AppColors.warn.withValues(alpha: 0.12),
                    ),
                  ],
                  if (level != null) ...[
                    const SizedBox(width: 6),
                    _Badge(
                      text: '${level.emoji} ${level.name}',
                      color: _levelColor(level.color),
                      soft: _levelColor(level.color).withValues(alpha: 0.12),
                    ),
                  ],
                  const Spacer(),
                  if (item.reward > 0)
                    Text(
                      '+${item.reward} 积分',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.success,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Color _levelColor(String key) {
    switch (key) {
      case 'red':
        return const Color(0xFFD84343);
      case 'amber':
        return const Color(0xFFD98A00);
      case 'blue':
        return const Color(0xFF2B6FD8);
      case 'green':
        return const Color(0xFF2F9E6B);
      default:
        return const Color(0xFF8A8A93);
    }
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color, required this.soft});

  final String text;
  final Color color;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// 众测平台顶部 tab：[众测平台] [测试专区] [第三个栏（后台可选）]。
class _TestTabBar extends StatelessWidget {
  const _TestTabBar({
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.surface2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            _tab(context, i, labels[i]),
          ],
        ],
      ),
    );
  }

  Widget _tab(BuildContext context, int value, String label) {
    final palette = AppPalette.of(context);
    final active = index == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => onChanged(value),
        child: Container(
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? palette.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? palette.primary : palette.text3,
            ),
          ),
        ),
      ),
    );
  }
}
