import 'package:cached_network_image/cached_network_image.dart';
// material 也导出了同名 ImageInfo（dart:ui 的），这里要的是我们自己的模型
import 'package:flutter/material.dart' hide ImageInfo;

import '../api/config.dart';
import '../models/topic.dart';
import '../theme/app_theme.dart';
import 'image_viewer.dart';

/// 帖子 / 评论附带的图片列表。
///
/// bbs-go 把附图放在独立的 `imageList` 字段里，正文不包含它们。
/// 详情页以前只渲染 `content`，所以带图的帖子在 App 里看着像没图。
class TopicImageGrid extends StatelessWidget {
  const TopicImageGrid({
    super.key,
    required this.images,
    this.maxWidth = double.infinity,
  });

  final List<ImageInfo> images;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final urls = images
        .map((image) => ApiConfig.media(image.display))
        .where((url) => url.isNotEmpty)
        .toList(growable: false);
    if (urls.isEmpty) return const SizedBox.shrink();

    final palette = AppPalette.of(context);
    // 单图铺满，多图走网格：两列，超过 4 张也只显示 4 格 + 「+N」
    if (urls.length == 1) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: _Tile(
          url: urls.first,
          palette: palette,
          onTap: () => showImageViewer(context, urls),
        ),
      );
    }

    const columns = 3;
    const gap = 6.0;
    final shown = urls.length > 9 ? urls.take(9).toList() : urls;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : maxWidth;
          final cell = (width - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (var i = 0; i < shown.length; i++)
                SizedBox(
                  width: cell,
                  height: cell,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Tile(
                        url: shown[i],
                        palette: palette,
                        square: true,
                        onTap: () =>
                            showImageViewer(context, urls, initialIndex: i),
                      ),
                      if (i == shown.length - 1 && urls.length > shown.length)
                        IgnorePointer(
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black45,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '+${urls.length - shown.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.url,
    required this.palette,
    required this.onTap,
    this.square = false,
  });

  final String url;
  final AppPalette palette;
  final VoidCallback onTap;
  final bool square;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: RetryNetworkImage(
          url: url,
          width: double.infinity,
          height: square ? double.infinity : null,
          fit: square ? BoxFit.cover : BoxFit.fitWidth,
          fallbackHeight: square ? 0 : 120,
          placeholder: (context) => Container(
            height: square ? null : 160,
            color: palette.surface2,
            alignment: Alignment.center,
            child: const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      ),
    );
  }
}

/// 带失败兜底和点按重试的网络图片。
///
/// 加载失败时显示灰底 +「图片加载失败 点按重试」；点一下会先清掉这张图的
/// 缓存再重建，不引入任何新图标（补丁不能改图标字体子集）。
class RetryNetworkImage extends StatefulWidget {
  const RetryNetworkImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.placeholder,
    this.fallbackHeight = 120,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget Function(BuildContext context)? placeholder;

  /// 失败占位的最小高度（宽高都是无限时用）。
  final double fallbackHeight;

  @override
  State<RetryNetworkImage> createState() => _RetryNetworkImageState();
}

class _RetryNetworkImageState extends State<RetryNetworkImage> {
  int _attempt = 0;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final width = widget.width;
    final height = widget.height;
    return CachedNetworkImage(
      key: ValueKey<int>(_attempt),
      imageUrl: widget.url,
      width: width,
      height: height,
      fit: widget.fit,
      placeholder: widget.placeholder == null
          ? null
          : (context, _) => widget.placeholder!(context),
      errorWidget: (context, _, _) => GestureDetector(
        onTap: () async {
          await CachedNetworkImage.evictFromCache(widget.url);
          if (mounted) setState(() => _attempt++);
        },
        child: Container(
          width: width != null && width.isFinite && width > 0 ? width : null,
          height: height != null && height.isFinite && height > 0
              ? height
              : null,
          constraints: widget.fallbackHeight > 0
              ? BoxConstraints(minHeight: widget.fallbackHeight)
              : null,
          color: palette.surface2,
          alignment: Alignment.center,
          padding: const EdgeInsets.all(4),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '图片加载失败 点按重试',
              style: TextStyle(fontSize: 11, height: 1.3, color: palette.text3),
            ),
          ),
        ),
      ),
    );
  }
}
