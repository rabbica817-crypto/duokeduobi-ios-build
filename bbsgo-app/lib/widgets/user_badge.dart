import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 身份牌。
///
/// 由站长发放，显示在用户名旁边——和管理员牌子同一个位置。
/// 一个用户可持有多块，但只佩戴一块（自己选）。
///
/// 和管理员牌子的区别：
///   - 管理员牌子看 `User.roles`（bbs-go 给的）
///   - 身份牌看商城数据里的 `badges`（论坛自己发的）
///   两者可以同时显示，互不占用。
class UserBadge {
  const UserBadge({
    required this.id,
    required this.userId,
    required this.text,
    required this.emoji,
    required this.color,
  });

  final String id;
  final String userId;
  final String text;
  final String emoji;

  /// 预设配色 key：blue / green / purple / orange / red / teal / gold / gray
  final String color;

  /// 牌子上的完整文字（含 emoji）
  String get label => emoji.isEmpty ? text : '$emoji $text';

  factory UserBadge.fromJson(Map<String, dynamic> json) {
    String s(String k) => (json[k] ?? '').toString();
    return UserBadge(
      id: s('id'),
      userId: s('userId'),
      text: s('text'),
      emoji: s('emoji'),
      color: s('color').isEmpty ? 'blue' : s('color'),
    );
  }

  /// 预设配色表。key 必须和服务端 badges.mjs 的 BADGE_COLORS 一致。
  static const Map<String, Color> colorMap = {
    'blue': Color(0xFF3B82F6),
    'green': Color(0xFF10B981),
    'purple': Color(0xFF8B5CF6),
    'orange': Color(0xFFF59E0B),
    'red': Color(0xFFEF4444),
    'teal': Color(0xFF14B8A6),
    'gold': Color(0xFFD4A017),
    'gray': Color(0xFF6B7280),
  };

  Color get tint => colorMap[color] ?? colorMap['blue']!;
}

/// 身份牌小组件：小圆角标签 + emoji + 文字。
///
/// 视觉上和管理员牌子区分开：
///   管理员牌子用「主色描边 + 极淡底」，身份牌用「实色底 + 白字」。
///   这样一眼能看出哪个是官方身份、哪个是发的称号。
class BadgeChip extends StatelessWidget {
  const BadgeChip({super.key, required this.badge, this.compact = true});

  final UserBadge badge;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = badge.tint;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 7,
        vertical: compact ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Text(
        badge.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 10 : 11,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: c,
        ),
      ),
    );
  }
}

/// 管理员牌子。和 Web 端的 `.role-tag` 对应。
///
/// owner 用主色（灰绿）实心，admin 用描边，和身份牌的实色区分开。
class StaffChip extends StatelessWidget {
  const StaffChip({super.key, required this.isOwner, this.compact = true});

  final bool isOwner;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 7,
        vertical: compact ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: palette.primary,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '管理员',
        maxLines: 1,
        style: TextStyle(
          fontSize: compact ? 10 : 11,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// 把「管理员牌子 + 身份牌」一起渲染。
///
/// 顺序：先管理员，再身份牌。管理员牌子是系统身份，优先级更高。
class UserTitleRow extends StatelessWidget {
  const UserTitleRow({
    super.key,
    required this.name,
    this.isStaff = false,
    this.isOwner = false,
    this.badge,
    this.compact = true,
    this.nameStyle,
  });

  final String name;
  final bool isStaff;
  final bool isOwner;
  final UserBadge? badge;
  final bool compact;
  final TextStyle? nameStyle;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final hasChip = isStaff || badge != null;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: nameStyle ??
                TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.text,
                ),
          ),
        ),
        if (hasChip) const SizedBox(width: 5),
        if (isStaff) StaffChip(isOwner: isOwner, compact: compact),
        if (isStaff && badge != null) const SizedBox(width: 4),
        if (badge != null) BadgeChip(badge: badge!, compact: compact),
      ],
    );
  }
}
