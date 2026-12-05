import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../api/config.dart';
import '../models/topic.dart';
import '../state/badge_cache.dart';
import '../theme/app_theme.dart';
import 'user_badge.dart';
import '../utils/format.dart';
import 'avatar.dart';
import 'image_viewer.dart';

/// 彩蛋：指定用户在特定日期的帖子显示金色描边 + 呼吸动画。
const _birthdayUserId = 'JKiEZVYABg6';
const _birthdayMonth = 11;
const _birthdayDay = 27;

bool _isBirthdayToday() {
  final now = DateTime.now();
  return now.month == _birthdayMonth && now.day == _birthdayDay;
}

class TopicCard extends StatefulWidget {
  const TopicCard({super.key, required this.topic, required this.onTap});

  final Topic topic;
  final VoidCallback onTap;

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
    final summary = plainText(
      topic.summary.isNotEmpty ? topic.summary : topic.content,
      max: 110,
    );
    final images = topic.imageList
        .where((image) => image.display.isNotEmpty)
        .take(3)
        .toList();

    final isBirthdayPost =
        _isBirthdayToday() && author?.id == _birthdayUserId;

    final card = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: softShadow(Theme.of(context).brightness),
      ),
      child: Material(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UserAvatar(
                      url: author?.avatar ?? '',
                      name: author?.displayName ?? '匿名',
                      size: 26,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            author?.displayName ?? '匿名',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: palette.text,
                            ),
                          ),
                          if (author?.isStaff == true)
                            _Pill(
                              text: '管理员',
                              color: palette.primary,
                              background: palette.primarySoft,
                            ),
                          // 身份牌（站长发放的称号），和管理员牌并列
                          if (author != null &&
                              BadgeCache.instance.get(author.id) != null)
                            BadgeChip(
                              badge: BadgeCache.instance.get(author.id)!,
                            ),
                          Text(
                            timeAgo(topic.createTime),
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.text3,
                            ),
                          ),
                          if (topic.category != null &&
                              topic.category!.name.isNotEmpty)
                            _Pill(
                              text: topic.category!.name,
                              color: palette.text2,
                              background: palette.surface2,
                            ),
                          if (topic.isQa)
                            _Pill(
                              text: topic.bountyScore > 0
                                  ? '悬赏 ${topic.bountyScore}'
                                  : (topic.isSolved ? '问答 · 已解决' : '问答'),
                              color: topic.isSolved
                                  ? AppColors.success
                                  : palette.primary,
                              background: topic.isSolved
                                  ? AppColors.success.withValues(alpha: 0.12)
                                  : palette.primarySoft,
                            ),
                          if (topic.sticky)
                            _Pill(
                              text: '置顶',
                              color: palette.primary,
                              background: palette.primarySoft,
                            ),
                          if (topic.recommend)
                            _Pill(
                              text: '精选',
                              color: AppColors.success,
                              background: AppColors.success.withValues(
                                alpha: 0.12,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  topic.title.isEmpty ? '(无标题)' : topic.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16.5,
                    height: 1.38,
                    fontWeight: FontWeight.w600,
                    color: palette.text,
                  ),
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    summary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.55,
                      color: palette.text2,
                    ),
                  ),
                ],
                if (images.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 78,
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
                                borderRadius: BorderRadius.circular(10),
                                child: CachedNetworkImage(
                                  imageUrl: ApiConfig.media(images[i].display),
                                  fit: BoxFit.cover,
                                  placeholder: (context, url) =>
                                      Container(color: palette.surface2),
                                  errorWidget: (context, url, error) =>
                                      Container(
                                        color: palette.surface2,
                                        alignment: Alignment.center,
                                        child: Icon(
                                          Icons.broken_image_outlined,
                                          size: 20,
                                          color: palette.text3,
                                        ),
                                      ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    _Metric(
                      icon: Icons.remove_red_eye_outlined,
                      text: compact(topic.viewCount),
                    ),
                    const SizedBox(width: 16),
                    _Metric(
                      icon: Icons.mode_comment_outlined,
                      text: compact(topic.commentCount),
                    ),
                    const SizedBox(width: 16),
                    _Metric(
                      icon: Icons.favorite_border_rounded,
                      text: compact(topic.likeCount),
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
            borderRadius: BorderRadius.circular(18),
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
              borderRadius: BorderRadius.circular(18),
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
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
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
        Icon(icon, size: 14, color: palette.text3),
        const SizedBox(width: 4),
        Text(text, style: TextStyle(fontSize: 12, color: palette.text3)),
      ],
    );
  }
}
