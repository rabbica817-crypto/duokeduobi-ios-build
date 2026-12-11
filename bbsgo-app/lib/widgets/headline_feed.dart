import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../models/headline.dart';
import '../pages/topic_detail_page.dart';
import '../state/badge_cache.dart';
import '../theme/app_theme.dart';
import 'app_scaffold.dart';
import 'state_views.dart';
import 'topic_card.dart';

/// 头条榜单：服务端按点赞 / 浏览热度算出来的前 20 条。
///
/// 和 [TopicFeed] 的区别：没有分页、没有时间筛选，整份榜单一次拉完，
/// 每分钟自动刷新一次（剩余时长和热度都会变）。
class HeadlineFeedView extends StatefulWidget {
  const HeadlineFeedView({
    super.key,
    this.header,
    this.topPadding = 8,
  });

  /// 跟着榜单一起滚动的顶部内容（横幅、公告等）。
  final Widget? header;

  final double topPadding;

  @override
  State<HeadlineFeedView> createState() => _HeadlineFeedViewState();
}

class _HeadlineFeedViewState extends State<HeadlineFeedView> {
  HeadlineFeed? _feed;
  bool _loading = true;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // 一分钟刷一次：有人点赞 / 浏览后榜单很快就会变
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = _feed == null);
    try {
      final feed = await HeadlineApi.feed();
      if (!mounted) return;
      setState(() {
        _feed = feed;
        _error = null;
        _loading = false;
      });
      final ids = feed.items
          .map((e) => e.topic.user?.id ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();
      if (ids.isNotEmpty) unawaited(BadgeCache.instance.ensure(ids));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '头条加载失败，请稍后重试';
        _loading = false;
      });
    }
  }

  Future<void> _openTopic(String id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => TopicDetailPage(topicId: id)),
    );
    // 回来刷新一次：刚点赞 / 浏览过，热度可能已经变了
    await _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final items = _feed?.items ?? const <HeadlineItem>[];
    final rules = _feed?.rules ?? HeadlineRules.empty;

    final slivers = <Widget>[
      if (widget.header != null) SliverToBoxAdapter(child: widget.header!),
      SliverToBoxAdapter(child: _buildNote(palette, rules)),
    ];

    if (_loading) {
      slivers.add(
        const SliverToBoxAdapter(
          child: SizedBox(height: 380, child: SkeletonFeed()),
        ),
      );
      return _refreshable(slivers);
    }

    if (_error != null && items.isEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(
              top: 48,
              bottom: bottomSafeInset(context) + 24,
            ),
            child: ErrorState(message: _error!, onRetry: () => _load()),
          ),
        ),
      );
      return _refreshable(slivers);
    }

    if (items.isEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(
              top: 40,
              bottom: bottomSafeInset(context) + 24,
            ),
            child: const EmptyState(
              // 基线字体里只有 local_fire_department_rounded，别换成 outlined
              icon: Icons.local_fire_department_rounded,
              title: '头条还在等第一个热门帖',
              description: '帖子被足够多的人点赞或浏览后会自动出现在这里',
            ),
          ),
        ),
      );
      return _refreshable(slivers);
    }

    slivers.add(
      SliverPadding(
        padding: EdgeInsets.fromLTRB(16, widget.topPadding, 16, 0),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final item = items[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _HeadlineBadge(meta: item.meta),
                    const SizedBox(height: 7),
                    TopicCard(
                      topic: item.topic,
                      onTap: () => _openTopic(item.topic.id),
                      showReplyHint: true,
                      sourceLabel: '头条推荐',
                    ),
                  ],
                ),
              );
            },
            childCount: items.length,
          ),
        ),
      ),
    );
    slivers.add(
      SliverPadding(
        padding: EdgeInsets.only(bottom: bottomSafeInset(context) + 8),
        sliver: SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Text(
                '没有更多了',
                style: TextStyle(fontSize: 12.5, color: palette.text3),
              ),
            ),
          ),
        ),
      ),
    );
    return _refreshable(slivers);
  }

  Widget _refreshable(List<Widget> slivers) {
    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: slivers,
      ),
    );
  }

  /// 榜头的一句规则说明，让用户知道怎么才能上头条
  Widget _buildNote(AppPalette palette, HeadlineRules rules) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0x14FF7A45),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.local_fire_department_rounded,
              size: 17,
              color: Color(0xFFFF7A45),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${rules.likeWindowMin} 分钟内 ${rules.likeThreshold} 人点赞，'
                '或 ${rules.viewWindowMin} 分钟内 ${rules.viewThreshold} 人浏览，'
                '自动上头条 ${rules.holdMin} 分钟',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: palette.text2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 卡片上方的小标题：头条标识 + 剩余时长 + 热度
class _HeadlineBadge extends StatelessWidget {
  const _HeadlineBadge({required this.meta});

  final HeadlineMeta meta;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final minutes = meta.leftSec <= 0 ? 0 : (meta.leftSec / 60).ceil();
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFFF7A45), Color(0xFFFF3D71)],
            ),
            borderRadius: BorderRadius.circular(999),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.local_fire_department_rounded,
                size: 12,
                color: Colors.white,
              ),
              SizedBox(width: 2),
              Text(
                '头条',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '还剩 $minutes 分钟',
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFFFF7A45),
          ),
        ),
        const Spacer(),
        Text(
          '热度 ${meta.heat}',
          style: TextStyle(fontSize: 11.5, color: palette.text3),
        ),
      ],
    );
  }
}
