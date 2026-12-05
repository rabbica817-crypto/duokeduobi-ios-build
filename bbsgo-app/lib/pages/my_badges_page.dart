import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/user_badge.dart';

/// 我的身份牌。
///
/// 列出站长发给我的全部牌子，可以选一块佩戴——佩戴后会显示在
/// 我的用户名旁边（帖子、评论、好友列表都会看到）。
///
/// 「只做入口，内容不做」：这一版只有列表 + 佩戴选择，
/// 没有牌子的详情页、没有获取途径、没有排序/筛选。
class MyBadgesPage extends StatefulWidget {
  const MyBadgesPage({super.key});

  @override
  State<MyBadgesPage> createState() => _MyBadgesPageState();
}

class _MyBadgesPageState extends State<MyBadgesPage> {
  List<UserBadge> _badges = const [];
  String _wornId = '';
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ShopApi.myBadges();
      if (!mounted) return;
      setState(() {
        _badges = r.badges;
        _wornId = r.wornId;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : '加载失败';
        _loading = false;
      });
    }
  }

  Future<void> _wear(UserBadge? badge) async {
    if (_busy) return;
    // 点已佩戴的那块 = 摘下
    final nextId = badge == null || badge.id == _wornId ? '' : badge.id;

    setState(() => _busy = true);
    try {
      final worn = await ShopApi.wearBadge(nextId);
      if (!mounted) return;
      setState(() {
        _wornId = worn;
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(worn.isEmpty ? '已摘下身份牌' : '已佩戴「${badge!.text}」')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : '操作失败')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
        title: const Text('身份牌'),
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    16,
                    20,
                    bottomSafeInset(context) + 32,
                  ),
                  children: [
                    if (_error != null) ...[
                      _ErrorBox(message: _error!, palette: palette),
                      const SizedBox(height: 16),
                    ],

                    Text(
                      '站长发放的身份牌会显示在你的名字旁边。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.6,
                        color: palette.text3,
                      ),
                    ),
                    const SizedBox(height: 20),

                    if (_badges.isEmpty)
                      _EmptyBox(palette: palette)
                    else ...[
                      Text(
                        '我的身份牌（${_badges.length}）',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: palette.text2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final b in _badges) ...[
                        _BadgeRow(
                          badge: b,
                          worn: b.id == _wornId,
                          busy: _busy,
                          palette: palette,
                          onTap: () => _wear(b),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (_wornId.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: OutlinedButton(
                            onPressed: _busy ? null : () => _wear(null),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: palette.text2,
                              side: BorderSide(color: palette.line),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: const Text('摘下身份牌'),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}

class _BadgeRow extends StatelessWidget {
  const _BadgeRow({
    required this.badge,
    required this.worn,
    required this.busy,
    required this.palette,
    required this.onTap,
  });

  final UserBadge badge;
  final bool worn;
  final bool busy;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = badge.tint;
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: worn ? c.withValues(alpha: 0.08) : palette.surface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: worn ? c.withValues(alpha: 0.5) : palette.line,
            width: worn ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            BadgeChip(badge: badge, compact: false),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                worn ? '正在佩戴' : '点击佩戴',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: worn ? FontWeight.w600 : FontWeight.w400,
                  color: worn ? c : palette.text3,
                ),
              ),
            ),
            if (worn)
              Icon(Icons.check_rounded, size: 18, color: c)
            else
              Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: palette.text3,
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyBox extends StatelessWidget {
  const _EmptyBox({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        children: [
          Icon(
            Icons.emoji_events_rounded,
            size: 30,
            color: palette.text3.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 12),
          Text(
            '还没有身份牌',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: palette.text2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '站长发放后会出现在这里',
            style: TextStyle(fontSize: 12.5, color: palette.text3),
          ),
        ],
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message, required this.palette});

  final String message;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 17, color: AppColors.danger),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, color: AppColors.danger),
            ),
          ),
        ],
      ),
    );
  }
}
