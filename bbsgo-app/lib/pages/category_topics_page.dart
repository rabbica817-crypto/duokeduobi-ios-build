import 'package:flutter/material.dart';

import '../models/category.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/feed_view.dart';
import 'topic_compose_page.dart';

class CategoryTopicsPage extends StatefulWidget {
  const CategoryTopicsPage({
    super.key,
    required this.category,
    this.showCompose = true,
  });

  final Category category;

  /// 公告专区这类「不能由普通用户发帖」的分区传 false，隐藏右下角发帖按钮。
  final bool showCompose;

  @override
  State<CategoryTopicsPage> createState() => _CategoryTopicsPageState();
}

class _CategoryTopicsPageState extends State<CategoryTopicsPage> {
  int _feedVersion = 0;

  Future<void> _openCompose() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) =>
            TopicComposePage(preselectedCategoryId: widget.category.id),
      ),
    );
    if (created == true && mounted) {
      setState(() => _feedVersion++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final category = widget.category;
    return AppScaffold(
      appBar: AppBar(
        title: Text(category.name),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
      ),
      floatingActionButton: category.isQa || !widget.showCompose
          ? null
          : FloatingActionButton(
              onPressed: _openCompose,
              backgroundColor: palette.primary,
              foregroundColor: Colors.white,
              tooltip: '发帖',
              child: const Icon(Icons.mode_comment_outlined, size: 22),
            ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (category.description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(
                  category.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: palette.text3),
                ),
              ),
            Expanded(
              child: TopicFeed(
                key: ValueKey<String>('cat-${category.id}-$_feedVersion'),
                categoryId: category.id,
                topPadding: 6,
                emptyTitle: '这个分区还没有帖子',
                emptyDescription: '换个分区看看，或者点右下角发第一帖',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
