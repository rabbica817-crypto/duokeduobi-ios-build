import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../models/topic.dart';
import '../pages/topic_detail_page.dart';
import '../state/badge_cache.dart';
import '../theme/app_theme.dart';
import 'app_scaffold.dart';
import 'state_views.dart';
import 'topic_card.dart';
import 'topic_masonry_card.dart';

/// 可复用的帖子信息流：下拉刷新 + 触底分页 + 骨架屏 / 空态 / 错误态。
///
/// 两种排布：
///   - 默认（`masonry: false`）：单列，用 TopicCard，左文右图。
///   - 瀑布流（`masonry: true`）：双列图文混排，用 TopicMasonryCard。
class TopicFeed extends StatefulWidget {
  const TopicFeed({
    super.key,
    this.categoryId,
    this.topPadding = 8,
    this.emptyTitle = '还没有内容',
    this.emptyDescription = '往下拉可以刷新',
    this.masonry = false,
    this.header,
    this.showRangeBar = true,
    this.showReplyHint = false,
  });

  final String? categoryId;
  final double topPadding;
  final String emptyTitle;
  final String emptyDescription;

  /// 是否用双列瀑布流排布。
  final bool masonry;

  /// 跟信息流一起滚动的顶部内容（公告、横幅、分区标签等）。
  final Widget? header;

  /// 是否显示「全部 / 一天内 / 一周内 / 一个月内」时间筛选条。
  /// 首页信息流不放筛选条，保持版面松散。
  final bool showRangeBar;

  /// 卡片底部是否显示「说说你的看法」引导行。
  final bool showReplyHint;

  @override
  State<TopicFeed> createState() => _TopicFeedState();
}

class _TopicFeedState extends State<TopicFeed> {
  final ScrollController _controller = ScrollController();
  final List<Topic> _items = [];

  String _cursor = '';
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  bool _busy = false;
  String? _error;

  /// 时间筛选：0 全部 / 1 一天内 / 2 一周内 / 3 一个月内。
  int _range = 0;

  int get _rangeMs {
    switch (_range) {
      case 1:
        return const Duration(days: 1).inMilliseconds;
      case 2:
        return const Duration(days: 7).inMilliseconds;
      case 3:
        return const Duration(days: 30).inMilliseconds;
      default:
        return 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void didUpdateWidget(covariant TopicFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.categoryId != widget.categoryId) {
      _cursor = '';
      _hasMore = true;
      _items.clear();
      _loading = true;
      _error = null;
      _load(reset: true);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onScroll);
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_controller.hasClients) return;
    if (_controller.position.extentAfter < 520) {
      _load(reset: false);
    }
  }

  Future<void> _load({required bool reset}) async {
    if (_busy) return;
    // 筛选模式一次性把页拉完，不再触底翻页
    if (!reset && _range > 0) return;
    if (!reset && (!_hasMore || _cursor.isEmpty)) return;
    _busy = true;
    if (mounted) {
      setState(() {
        if (reset) {
          _loading = _items.isEmpty;
          _error = null;
        } else {
          _loadingMore = true;
        }
      });
    }

    try {
      if (reset && _range > 0) {
        // 列表按「最后回复时间」排序，不能只为 createTime 提前收手，
        // 所以筛选时把页全部拉完（论坛体量小，最多 30 页）再按发帖时间过滤。
        final all = <Topic>[];
        var cursor = '';
        var hasMore = true;
        var guard = 0;
        while (hasMore && guard < 30) {
          final page = await ForumApi.topics(
            categoryId: widget.categoryId,
            cursor: cursor.isEmpty ? null : cursor,
          );
          all.addAll(page.items);
          cursor = page.cursor;
          hasMore = page.hasMore && cursor.isNotEmpty;
          guard++;
        }
        final cutoff = DateTime.now().millisecondsSinceEpoch - _rangeMs;
        final filtered =
            all.where((t) => t.createTime >= cutoff).toList(growable: false);
        if (!mounted) return;
        setState(() {
          _items
            ..clear()
            ..addAll(filtered);
          _cursor = '';
          _hasMore = false;
          _error = null;
        });
      } else {
        final page = await ForumApi.topics(
          categoryId: widget.categoryId,
          cursor: reset ? null : _cursor,
        );
        if (!mounted) return;
        setState(() {
          if (reset) {
            _items
              ..clear()
              ..addAll(page.items);
          } else {
            _items.addAll(page.items);
          }
          _cursor = page.cursor;
          _hasMore = page.hasMore;
          _error = null;
        });
      }

      // 拿到列表后，批量拉一次这些作者的身份牌。
      // 不 await：身份牌是装饰，不能让它的网络请求拖慢列表渲染。
      // 拉到后 BadgeCache 会 notify，界面自动补上牌子。
      final ids = _items
          .map((t) => t.user?.id ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();
      if (ids.isNotEmpty) unawaited(BadgeCache.instance.ensure(ids));
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        if (reset) _items.clear();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请稍后重试';
        if (reset) _items.clear();
      });
    } finally {
      _busy = false;
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _openTopic(Topic topic) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => TopicDetailPage(topicId: topic.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return _buildFeedBody(context, palette);
  }

  /// 时间筛选条：全部 / 一天内 / 一周内 / 一个月内。
  Widget _buildRangeBar(AppPalette palette) {
    const labels = ['全部', '一天内', '一周内', '一个月内'];
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        itemCount: labels.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final active = _range == index;
          return GestureDetector(
            onTap: () {
              if (_range == index || _busy) return;
              setState(() {
                _range = index;
                _items.clear();
                _cursor = '';
                _hasMore = true;
                _loading = true;
                _error = null;
              });
              _load(reset: true);
            },
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              decoration: BoxDecoration(
                color: active ? palette.primary : palette.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: active ? Colors.transparent : palette.line,
                ),
              ),
              child: Text(
                labels[index],
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? Colors.white : palette.text2,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFeedBody(BuildContext context, AppPalette palette) {
    final slivers = <Widget>[
      if (widget.header != null) SliverToBoxAdapter(child: widget.header!),
      if (widget.showRangeBar)
        SliverToBoxAdapter(child: _buildRangeBar(palette)),
    ];

    if (_loading && _items.isEmpty) {
      slivers.add(
        const SliverToBoxAdapter(
          child: SizedBox(height: 420, child: SkeletonFeed()),
        ),
      );
      return _refreshable(slivers);
    }

    if (_error != null && _items.isEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(
              top: 60,
              bottom: bottomSafeInset(context) + 24,
            ),
            child: ErrorState(
              message: _error!,
              onRetry: () => _load(reset: true),
            ),
          ),
        ),
      );
      return _refreshable(slivers);
    }

    if (_items.isEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(
              top: 48,
              bottom: bottomSafeInset(context) + 24,
            ),
            child: EmptyState(
              icon: Icons.forum_outlined,
              title: widget.emptyTitle,
              description: widget.emptyDescription,
            ),
          ),
        ),
      );
      return _refreshable(slivers);
    }

    slivers.add(
      SliverPadding(
        padding: EdgeInsets.fromLTRB(16, widget.topPadding, 16, 0),
        sliver: widget.masonry
            ? SliverToBoxAdapter(child: _buildMasonryBody())
            : SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: TopicCard(
                      topic: _items[index],
                      onTap: () => _openTopic(_items[index]),
                      showReplyHint: widget.showReplyHint,
                    ),
                  ),
                  childCount: _items.length,
                ),
              ),
      ),
    );
    slivers.add(
      SliverPadding(
        padding: EdgeInsets.only(bottom: bottomSafeInset(context) + 8),
        sliver: SliverToBoxAdapter(child: _buildFooter(palette)),
      ),
    );
    return _refreshable(slivers);
  }

  /// 顶部内容（公告、横幅、分区标签、时间筛选）和帖子共用一个滚动视图。
  Widget _refreshable(List<Widget> slivers) {
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: CustomScrollView(
        controller: _controller,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: slivers,
      ),
    );
  }

  /// 双列瀑布流。
  ///
  /// 为什么不用 GridView：GridView 的每行高度必须一致，图片比例不同就会
  /// 出现大片空白。瀑布流要的是「每一列各自往下堆」，所以用两个 Column
  /// 作为 CustomScrollView 里的一整块内容。
  ///
  /// 分配策略：把每张卡片放进**当前较矮的那一列**。
  /// 如果简单地「奇偶交替」，两列高度会越差越多，最后一边长一边短。
  /// 高度用估算（见 _estimateHeight），不需要精确——只要相对关系对，
  /// 分配结果就是均衡的。
  Widget _buildMasonryBody() {
    final left = <int>[];
    final right = <int>[];
    double leftH = 0;
    double rightH = 0;

    for (var i = 0; i < _items.length; i++) {
      final h = _estimateHeight(_items[i]);
      if (leftH <= rightH) {
        left.add(i);
        leftH += h;
      } else {
        right.add(i);
        rightH += h;
      }
    }

    Widget column(List<int> indexes) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final i in indexes)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TopicMasonryCard(
                topic: _items[i],
                onTap: () => _openTopic(_items[i]),
              ),
            ),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: column(left)),
        const SizedBox(width: 12),
        Expanded(child: column(right)),
      ],
    );
  }

  /// 估算卡片高度，只用来决定「放进哪一列」。
  ///
  /// 不追求精确——真实高度要等布局完成才知道，而那时候再调整会导致
  /// 视觉跳动。用估算做一次分配，效果已经足够均衡。
  double _estimateHeight(Topic topic) {
    final hasImage = topic.imageList.any((e) => e.display.isNotEmpty);
    // 图片按 190 估（取 min 120 和 max 260 的中间偏上）
    double h = hasImage ? 190 + 12 : 0;
    h += 32; // 上下内边距
    // 标题最多两行，每行约 20
    final titleLen = topic.title.length;
    h += titleLen > 18 ? 40 : 20;
    // 说明
    h += 18;
    // 元信息
    h += 12 + 16;
    return h;
  }

  Widget _buildFooter(AppPalette palette) {
    if (_loadingMore) {
      return const LoadingRow(text: '加载更多');
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: TextButton(
            onPressed: () => _load(reset: false),
            child: Text(_error!),
          ),
        ),
      );
    }
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            '没有更多了',
            style: TextStyle(fontSize: 12.5, color: palette.text3),
          ),
        ),
      );
    }
    return const SizedBox(height: 24);
  }
}
