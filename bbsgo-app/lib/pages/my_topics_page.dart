import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../models/topic.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/state_views.dart';
import '../widgets/topic_card.dart';
import 'topic_detail_page.dart';

/// 我的帖子：只拉当前用户发布过的帖子，方便回来看别人的回复。
///
/// 接口是 /api/topic/user_topics，和网页版个人主页用的是同一个。
/// 列表项复用 TopicCard，点击进详情；下拉刷新 + 触底分页。
class MyTopicsPage extends StatefulWidget {
  const MyTopicsPage({super.key, required this.userId});

  final String userId;

  @override
  State<MyTopicsPage> createState() => _MyTopicsPageState();
}

class _MyTopicsPageState extends State<MyTopicsPage> {
  final ScrollController _controller = ScrollController();
  final List<Topic> _items = [];

  String _cursor = '';
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
    _load(reset: true);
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
      final page = await ForumApi.userTopics(
        userId: widget.userId,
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
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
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

  Future<void> _openTopic(Topic topic) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => TopicDetailPage(topicId: topic.id),
      ),
    );
    // 详情页里可能删了自己的帖子，回来刷新一次。
    if (mounted) await _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return AppScaffold(
      appBar: AppBar(
        title: const Text('我的帖子'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
      ),
      body: SafeArea(top: false, child: _buildBody(palette)),
    );
  }

  Widget _buildBody(AppPalette palette) {
    if (_loading && _items.isEmpty) {
      return const SkeletonFeed();
    }

    if (_error != null && _items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: EdgeInsets.only(
            top: 60,
            bottom: bottomSafeInset(context) + 24,
          ),
          children: [
            ErrorState(message: _error!, onRetry: () => _load(reset: true)),
          ],
        ),
      );
    }

    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: EdgeInsets.only(
            top: 48,
            bottom: bottomSafeInset(context) + 24,
          ),
          children: const [
            EmptyState(
              icon: Icons.forum_outlined,
              title: '还没有发过帖子',
              description: '去首页发第一帖吧',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.builder(
        controller: _controller,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          bottomSafeInset(context) + 24,
        ),
        itemCount: _items.length + 1,
        itemBuilder: (context, index) {
          if (index == _items.length) return _buildFooter(palette);
          final topic = _items[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TopicCard(
              topic: topic,
              onTap: () => _openTopic(topic),
            ),
          );
        },
      ),
    );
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
