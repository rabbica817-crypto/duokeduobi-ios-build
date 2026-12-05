import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

import '../api/config.dart';
import '../theme/app_theme.dart';
import 'image_viewer.dart';

final RegExp _htmlTag = RegExp(r'<[a-z][\s\S]*>', caseSensitive: false);

/// 正文里裸露的图片地址。
///
/// bbs-go 把附图放在独立的 imageList 字段里，正文只留一行地址；网页端
/// 粘贴图片也常是这个形态。以前这里直接当普通文字渲染，用户看到的就是
/// 一串 /res/uploads/...png。
final RegExp _imageUrl = RegExp(
  r'https?://\S+?\.(?:png|jpe?g|gif|webp|bmp)(?:\?\S*)?'
  r'|/(?:res|static)/\S+?\.(?:png|jpe?g|gif|webp|bmp)(?:\?\S*)?',
  caseSensitive: false,
);


/// 帖子正文：富文本走 HtmlWidget，markdown / 纯文本走 MarkdownBody。
/// 图片统一补全域名并可点开大图。
class RichContent extends StatelessWidget {
  const RichContent({super.key, required this.raw});

  final String raw;

  @override
  Widget build(BuildContext context) {
    final text = raw.trim();
    if (text.isEmpty) {
      return Text(
        '这个帖子没有正文',
        style: TextStyle(color: AppPalette.of(context).text3, fontSize: 14),
      );
    }

    final palette = AppPalette.of(context);
    final isHtml = _htmlTag.hasMatch(text);
    final data = _absolute(_withImages(text, html: isHtml));

    if (isHtml) {
      return HtmlWidget(
        data,
        textStyle: TextStyle(fontSize: 15.5, height: 1.72, color: palette.text),
        onTapImage: (metadata) {
          final sources = metadata.sources.map((source) => source.url).toList();
          if (sources.isEmpty) return;
          showImageViewer(context, sources);
        },
      );
    }

    return MarkdownBody(
      data: data,
      selectable: false,
      styleSheet: _styleSheet(context, palette),
      sizedImageBuilder: (config) {
        final url = ApiConfig.media(config.uri.toString());
        if (url.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: GestureDetector(
            onTap: () => showImageViewer(context, [url]),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: CachedNetworkImage(
                imageUrl: url,
                width: double.infinity,
                fit: BoxFit.fitWidth,
                placeholder: (context, value) => Container(
                  height: 160,
                  color: palette.surface2,
                  alignment: Alignment.center,
                  child: const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                errorWidget: (context, value, error) => Container(
                  height: 120,
                  color: palette.surface2,
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: palette.text3,
                    size: 28,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 把正文里裸露的图片地址补成 markdown / html 图片语法。
  ///
  /// bbs-go 把图片放在独立的 imageList 字段里，正文只留一行地址；
  /// 网页端编辑器有时候也是这个形态。不补的话 App 里就是一行文字。
  String _withImages(String input, {required bool html}) {
    final lines = input.split('\n');
    final out = <String>[];

    for (final line in lines) {
      final trimmed = line.trim();
      // 已经是图片语法的不重复包
      final alreadyImage =
          trimmed.contains('![') || trimmed.toLowerCase().contains('<img');
      if (!alreadyImage) {
        final match = _imageUrl.firstMatch(trimmed);
        // 整行就是一个图片地址 → 变成图片
        if (match != null && match.group(0) == trimmed) {
          out.add(html ? '<img src="$trimmed" />' : '![]($trimmed)');
          continue;
        }
      }
      out.add(line);
    }

    var text = out.join('\n');
    if (!html) {
      // 行内的图片地址变成可点链接，不强行变图片，保持阅读节奏
      text = text.replaceAllMapped(_imageUrl, (match) {
        final url = match.group(0)!;
        // 已经在 ![](...) 或 src="..." 里的不动
        final start = match.start;
        if (start >= 2 && text.substring(start - 2, start) == '](') {
          return url;
        }
        if (start >= 5 && text.substring(start - 5, start).toLowerCase() == 'src="') {
          return url;
        }
        return '[$url]($url)';
      });
    }
    return text;
  }

  /// markdown / html 里常见的 /res/uploads 相对路径补成完整地址。
  String _absolute(String input) {
    return input
        .replaceAll('src="/', 'src="${ApiConfig.forumBase}/')
        .replaceAll("src='/", "src='${ApiConfig.forumBase}/")
        .replaceAll('](/', '](${ApiConfig.forumBase}/');
  }

  MarkdownStyleSheet _styleSheet(BuildContext context, AppPalette palette) {
    final base = TextStyle(fontSize: 15.5, height: 1.75, color: palette.text);
    return MarkdownStyleSheet(
      p: base,
      blockSpacing: 12,
      h1: base.copyWith(fontSize: 22, fontWeight: FontWeight.w700),
      h1Padding: const EdgeInsets.only(top: 6, bottom: 6),
      h2: base.copyWith(fontSize: 19.5, fontWeight: FontWeight.w700),
      h2Padding: const EdgeInsets.only(top: 6, bottom: 4),
      h3: base.copyWith(fontSize: 17.5, fontWeight: FontWeight.w600),
      h3Padding: const EdgeInsets.only(top: 4, bottom: 2),
      h4: base.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      h5: base.copyWith(fontSize: 15.5, fontWeight: FontWeight.w600),
      h6: base.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      em: base.copyWith(fontStyle: FontStyle.italic),
      strong: base.copyWith(fontWeight: FontWeight.w700),
      a: base.copyWith(color: palette.primary, decoration: TextDecoration.none),
      code: TextStyle(
        fontSize: 13.5,
        fontFamily: 'monospace',
        color: palette.text,
        backgroundColor: palette.surface2,
      ),
      codeblockDecoration: BoxDecoration(
        color: palette.surface2,
        borderRadius: BorderRadius.circular(10),
      ),
      codeblockPadding: const EdgeInsets.all(12),
      blockquote: base.copyWith(color: palette.text2),
      blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      blockquoteDecoration: BoxDecoration(
        color: palette.primarySoft,
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: palette.primary, width: 3)),
      ),
      listBullet: base.copyWith(
        color: palette.primary,
        fontWeight: FontWeight.w600,
      ),
      listIndent: 22,
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.line, width: 1)),
      ),
      tableBorder: TableBorder.all(color: palette.line, width: 1),
      tableHead: base.copyWith(fontWeight: FontWeight.w600),
      tableBody: base,
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    );
  }
}
