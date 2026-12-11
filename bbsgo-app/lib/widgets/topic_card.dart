import 'package:flutter/material.dart';

import '../api/config.dart';
import '../models/topic.dart';
import '../state/badge_cache.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'avatar.dart';
import 'image_viewer.dart';
import 'topic_image_grid.dart';
import 'user_badge.dart';

/// 彩蛋：指定用户在特定日期的帖子显示金色描边 + 呼吸动画。
const _birthdayUserId = 'JKiEZVYABg6';
const _birthdayMonth = 11;
const _birthdayDay = 27;

bool _isBirthdayToday() {
  final now = DateTime.now();
  return now.month == _birthdayMonth && now.day == _birthdayDay;
}

/// 信息流卡片。
///
/// 3.6.0 起按新版首页设计稿放宽：更大的圆角与内边距、作者区多一行来源、
/// 正文最多 4 行、底部可选的「说说你的看法」引导行。
/// 所有图标都在补丁基线字体里，新增图标会让 Shorebird 补丁被拒。
class TopicCard extends StatefulWidget {
  const TopicCard({
    super.key,
    required this.topic,
    required this.onTap,
    this.showReplyHint = false,
    this.sourceLabel,
  });

  final Topic topic;
  final VoidCallback onTap;

  /// 是否在卡片底部显示「说说你的看法」引导行（首页信息流用）。
  final bool showReplyHint;

  /// 来源文案，为空时用分区名。
  final String? sourceLabel;

  @override
  State<TopicCard> createState() => _TopicCardState();
}

class _TopicCardState extends State<TopicCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glowCtrl;
  late final Animation<double> _glow;

  @override
  void initState() {
    super.initState();
    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _glow = Tween<double>(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(parent: _glowCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _glowCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final topic = widget.topic;
    final onTap = widget.onTap;
    final author = topic.user;
    final name = author?.displayName ?? '匿名';
    final summary = plainText(
      topic.summary.isNotEmpty ? topic.summary : topic.content,
      max: 220,
    );
    final images = topic.imageList
        .where((image) => image.display.isNotEmpty)
        .take(3)
        .toList();

    final customSource = widget.sourceLabel?.trim() ?? '';
    final source = customSource.isNotEmpty
        ? customSource
        : (topic.category?.name.trim().isNotEmpty == true
              ? topic.category!.name.trim()
              : '薪火社区');

    final isBirthdayPost =
        _isBirthdayToday() && author?.id == _birthdayUserId;

    final tags = <Widget>[
      if (topic.sticky)
        _Pill(text: '置顶', color: palette.primary, background: palette.primarySoft),
      if (topic.recommend)
        _Pill(
          text: '精选',
          color: AppColors.success,
          background: AppColors.success.withValues(alpha: 0.12),
        ),
      if (topic.isQa)
        _Pill(
          text: topic.bountyScore > 0
              ? '悬赏 ${topic.bountyScore}'
              : (topic.isSolved ? '问答 · 已解决' : '问答'),
          color: topic.isSolved ? AppColors.success : palette.primary,
          background: topic.isSolved
              ? AppColors.success.withValues(alpha: 0.12)
              : palette.primarySoft,
        ),
      if (author?.isStaff == true)
        _Pill(
          text: '管理员',
          color: palette.primary,
          background: palette.primarySoft,
        ),
    ];

    final card = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: softShadow(Theme.of(context).brightness),
      ),
      child: Material(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 作者区：头像 + 昵称 + 来源行
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UserAvatar(
                      url: author?.avatar ?? '',
                      name: name,
                      size: 34,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: palette.text,
                                  ),
                                ),
                              ),
                              if (author != null &&
                                  BadgeCache.instance.get(author.id) != null) ...[
                                const SizedBox(width: 6),
                                BadgeChip(
                                  badge: BadgeCache.instance.get(author.id)!,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '来自 $source · ${timeAgo(topic.createTime)}',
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
                  ],
                ),
                if (topic.title.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    topic.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      height: 1.42,
                      fontWeight: FontWeight.w600,
                      color: palette.text,
                    ),
                  ),
                ],
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text(
                    summary,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.65,
                      color: palette.text2,
                    ),
                  ),
                ],
                if (images.isNotEmpty) ...[
                  const SizedBox(height: 13),
                  if (images.length == 1)
                    GestureDetector(
                      onTap: () => showImageViewer(
                        context,
                        images.map((image) => image.display).toList(),
                        initialIndex: 0,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          width: double.infinity,
                          height: 172,
                          child: RetryNetworkImage(
                            url: ApiConfig.media(images.first.display),
                            fit: BoxFit.cover,
                            fallbackHeight: 172,
                            placeholder: (context) =>
                                Container(color: palette.surface2),
                          ),
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      height: 100,
                      child: Row(
                        children: [
                          for (var i = 0; i < images.length; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            Expanded(
                              child: GestureDetector(
                                onTap: () => showImageViewer(
                                  context,
                                  images.map((image) => image.display).toList(),
                                  initialIndex: i,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: RetryNetworkImage(
                                    url: ApiConfig.media(images[i].display),
                                    fit: BoxFit.cover,
                                    fallbackHeight: 100,
                                    placeholder: (context) =>
                                        Container(color: palette.surface2),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(spacing: 6, runSpacing: 6, children: tags),
                ],
                if (widget.showReplyHint) ...[
                  const SizedBox(height: 14),
                  GestureDetector(
                    onTap: onTap,
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: palette.surface2,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        children: [
                          UserAvatar(
                            url: Session.instance.user?.avatar ?? '',
                            name: Session.instance.user?.displayName ?? '我',
                            size: 28,
                          ),
                          const SizedBox(width: 9),
                          Text(
                            '说说你的看法',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: palette.text3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    _Metric(
                      icon: Icons.favorite_border_rounded,
                      text: compact(topic.likeCount),
                    ),
                    const Spacer(),
                    _Metric(
                      icon: Icons.mode_comment_outlined,
                      text: compact(topic.commentCount),
                    ),
                    const Spacer(),
                    _Metric(
                      icon: Icons.remove_red_eye_outlined,
                      text: compact(topic.viewCount),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!isBirthdayPost) return card;

    // 生日彩蛋：金色呼吸描边 + 光晕
    return AnimatedBuilder(
      animation: _glow,
      builder: (_, __) {
        final g = _glow.value;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFFFD700).withOpacity(0.35 * g),
                blurRadius: 18 * g,
                spreadRadius: 2 * g,
              ),
            ],
          ),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: Color.lerp(
                        const Color(0xFFFFD700),
                        const Color(0xFFFFA500),
                        g) ??
                    const Color(0xFFFFD700),
                width: 2.2 * g + 0.8,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(1.5),
              child: card,
            ),
          ),
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.text,
    required this.color,
    required this.background,
  });

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          height: 1.4,
          fontWeight: FontWeight.w500,
          color: color,
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17, color: palette.text3),
        const SizedBox(width: 5),
        Text(text, style: TextStyle(fontSize: 12.5, color: palette.text3)),
      ],
    );
  }
}
