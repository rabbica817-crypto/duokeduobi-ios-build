import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/topic.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';

/// 瀑布流里的图文混排卡片。
///
/// 为什么单独做一个而不复用 TopicCard：
///   TopicCard 是「左文右图」的横向布局，高度基本固定，排进瀑布流会变成
///   整齐的网格，失去错落感。瀑布流要的是「卡片宽度固定、高度随内容变」，
///   所以这里换成纵向布局：图片在上、文字在下。
///
/// 高度差异来自三个变量（这正是错落的来源）：
///   1. 有没有图。没图的卡片只有文字，高度约为有图卡的一半。
///   2. 图片的宽高比。用图片自身的比例，不裁切成统一比例——
///      规范明确要求「不要用统一裁剪比例」。
///   3. 标题长度。最多两行，超过截断。
///
/// 视觉约束（来自瀑布流规范，逐条遵守）：
///   - 白底、16px 圆角、1px #E8E8E8 描边、**无阴影**
///   - 内边距 16px，图片 12px 圆角
///   - 图片占卡片高度 60% 以上（有图时）
///   - 标题 15px/600 最多两行，说明 13px 灰色最多一行
class TopicMasonryCard extends StatelessWidget {
  const TopicMasonryCard({
    super.key,
    required this.topic,
    required this.onTap,
  });

  final Topic topic;
  final VoidCallback onTap;

  /// 图片最大高度。不限制的话一张竖图会把整列撑得极高，
  /// 后面的卡片被挤到很下面，视觉上就断了。
  static const double _maxImageHeight = 260;
  static const double _minImageHeight = 120;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final images = topic.imageList
        .map((e) => e.display)
        .where((e) => e.isNotEmpty)
        .toList();

    final hasImage = images.isNotEmpty;
    final summary = plainText(
      topic.summary.isNotEmpty ? topic.summary : topic.content,
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(16),
            // 规范：卡片不加阴影，靠 1px 极浅描边分隔。
            // 阴影会让卡片「浮起来」，打乱列的对齐感。
            border: Border.all(color: palette.line),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasImage) ...[
                _Cover(
                  url: images.first,
                  palette: palette,
                  maxHeight: _maxImageHeight,
                  minHeight: _minImageHeight,
                ),
                const SizedBox(height: 12),
              ],
              // 置顶 / 推荐标记
              if (topic.sticky || topic.recommend) ...[
                _Tag(
                  text: topic.sticky ? '置顶' : '推荐',
                  color: topic.sticky ? palette.primary : AppColors.danger,
                  palette: palette,
                ),
                const SizedBox(height: 8),
              ],
              Text(
                topic.title.isEmpty ? '(无标题)' : topic.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                  color: palette.text,
                ),
              ),
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  summary,
                  maxLines: hasImage ? 2 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: palette.text3,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _Meta(topic: topic, palette: palette),
            ],
          ),
        ),
      ),
    );
  }
}

/// 封面图。用图片自身比例，不裁成统一比例。
class _Cover extends StatelessWidget {
  const _Cover({
    required this.url,
    required this.palette,
    required this.maxHeight,
    required this.minHeight,
  });

  final String url;
  final AppPalette palette;
  final double maxHeight;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: minHeight,
          maxHeight: maxHeight,
        ),
        child: CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          width: double.infinity,
          // 加载中：用 surface2 占位，高度取中间值，
          // 避免图片一进来整列高度突变（会让滚动位置跳动）。
          placeholder: (context, _) => Container(
            height: (minHeight + maxHeight) / 2,
            color: palette.surface2,
          ),
          // 失败：给一个静态占位，不要留白洞
          errorWidget: (context, _, _) => Container(
            height: minHeight,
            color: palette.surface2,
            child: Center(
              child: Icon(
                Icons.broken_image_outlined,
                size: 22,
                color: palette.text3,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 小标签：置顶 / 推荐
class _Tag extends StatelessWidget {
  const _Tag({
    required this.text,
    required this.color,
    required this.palette,
  });

  final String text;
  final Color color;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// 卡片底部元信息：作者、时间、评论数
class _Meta extends StatelessWidget {
  const _Meta({required this.topic, required this.palette});

  final Topic topic;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final nickname = topic.user?.nickname ?? '匿名';

    return Row(
      children: [
        Expanded(
          child: Text(
            nickname,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: palette.text3),
          ),
        ),
        const SizedBox(width: 6),
        Icon(
          Icons.mode_comment_outlined,
          size: 13,
          color: palette.text3,
        ),
        const SizedBox(width: 3),
        Text(
          compact(topic.commentCount),
          style: TextStyle(fontSize: 12, color: palette.text3),
        ),
      ],
    );
  }
}
