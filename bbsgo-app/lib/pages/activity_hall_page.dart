import 'package:flutter/material.dart';

import 'dart:async';

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../models/activity.dart';
import '../models/checkin.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/state_views.dart';
import 'activity_page.dart';
import 'beta_page.dart';
import 'survey_page.dart';

/// 活动大厅：众测平台入口 + 活动列表（每日签到等）。
///
/// 数据来自 /activity-api/bootstrap。客户端当前能直接参与的只有签到，
/// 投稿 / 问卷 / 网页活动引导回网页版（App 补丁里没有 WebView，跳不了内嵌页）。
class ActivityHallPage extends StatefulWidget {
  const ActivityHallPage({super.key});

  @override
  State<ActivityHallPage> createState() => _ActivityHallPageState();
}

class _ActivityHallPageState extends State<ActivityHallPage> {
  ActivityBootstrap? _data;
  CheckinState? _formalCheckin;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ShopApi.activityBootstrap();
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
      if (ApiConfig.testMode) unawaited(_loadFormalCheckin());
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '活动加载失败，请稍后重试';
        _loading = false;
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openBeta() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const BetaPage()),
    );
  }

  Future<void> _loadFormalCheckin() async {
    if (!ApiConfig.testMode) return;
    try {
      final state = await ShopApi.checkinState(formal: true);
      if (mounted) setState(() => _formalCheckin = state);
    } catch (_) {
      // 正式服签到状态失败不影响活动大厅
    }
  }

  Future<void> _openFormalCheckin() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const ActivityPage(formal: true)),
    );
    if (mounted) await _loadFormalCheckin();
  }

  Future<void> _openActivity(ActivityInfo activity) async {
    if (activity.isCheckin) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (context) => const ActivityPage()),
      );
      // 签到回来刷新大厅卡片上的连签数
      if (mounted) await reload();
    } else if (activity.isSurvey) {
      final submitted = _data?.submittedSurveys.contains(activity.id) ?? false;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => SurveyPage(
            activity: activity,
            alreadySubmitted: submitted,
          ),
        ),
      );
      // 提交回来刷新「已提交」标记
      if (mounted) await reload();
    } else {
      _toast('「${activity.title}」暂只支持网页版参与');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AppScaffold(
      appBar: AppBar(
        title: const Text('活动大厅'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const LoadingRow(text: '正在加载活动')
            : _error != null
                ? ErrorState(message: _error!, onRetry: reload)
                : RefreshIndicator(
                    onRefresh: reload,
                    color: palette.primary,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                      children: [
                        _BetaEntryCard(onTap: _openBeta),
                        if (ApiConfig.testMode) ...[
                          const SizedBox(height: 12),
                          _FormalCheckinCard(
                            checkin: _formalCheckin,
                            onTap: _openFormalCheckin,
                          ),
                        ],
                        const SizedBox(height: 20),
                        _SectionHeader(
                          title: '进行中的活动',
                          trailing: '${(_data?.activities.length ?? 0)} 个',
                        ),
                        const SizedBox(height: 10),
                        if ((_data?.activities ?? const []).isEmpty)
                          const EmptyState(
                            icon: Icons.emoji_events_rounded,
                            title: '暂无活动',
                            description: '站长上架新活动后会出现在这里',
                          )
                        else
                          for (final a in _data!.activities) ...[
                            _ActivityCard(
                              activity: a,
                              checkin: a.isCheckin ? _data?.checkin : null,
                              onTap: () => _openActivity(a),
                            ),
                            const SizedBox(height: 12),
                          ],
                        SizedBox(height: bottomSafeInset(context)),
                      ],
                    ),
                  ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Row(
      children: [
        Container(
          width: 4,
          height: 16,
          decoration: BoxDecoration(
            color: palette.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
            color: palette.text,
          ),
        ),
        const Spacer(),
        if (trailing != null)
          Text(trailing!, style: TextStyle(fontSize: 12, color: palette.text3)),
      ],
    );
  }
}

/// 众测平台入口卡（常驻置顶，和活动列表分开）。
class _BetaEntryCard extends StatelessWidget {
  const _BetaEntryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.primarySoft,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: palette.primary,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '众测平台',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: palette.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '反馈 bug、提建议，处理进度与积分奖励在这里跟踪',
                      style: TextStyle(fontSize: 12.5, color: palette.text2),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: palette.text3),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormalCheckinCard extends StatelessWidget {
  const _FormalCheckinCard({required this.checkin, required this.onTap});

  final CheckinState? checkin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final signed = checkin?.signedToday ?? false;
    final streak = checkin?.streak ?? 0;

    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.surface2,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text('📅', style: TextStyle(fontSize: 24)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '正式服签到',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: palette.text,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _Tag(text: '正式服', color: palette.primary, soft: palette.primarySoft),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      signed
                          ? '今日已签到 · 连签 $streak 天'
                          : '今日未签到 · 连签 $streak 天',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: signed ? AppColors.success : palette.primary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: palette.text3),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.activity,
    required this.checkin,
    required this.onTap,
  });

  final ActivityInfo activity;
  final CheckinState? checkin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final signed = activity.isCheckin && (checkin?.signedToday ?? false);
    final streak = activity.isCheckin ? (checkin?.streak ?? 0) : 0;

    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.surface2,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  activity.emoji.isNotEmpty ? activity.emoji : '✨',
                  style: const TextStyle(fontSize: 24),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            activity.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: palette.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _Tag(
                          text: activity.kindLabel,
                          color: palette.primary,
                          soft: palette.primarySoft,
                        ),
                        if (ApiConfig.testMode && activity.isCheckin) ...[
                          const SizedBox(width: 6),
                          _Tag(
                            text: '测试服',
                            color: palette.primary,
                            soft: palette.primarySoft,
                          ),
                        ],
                      ],
                    ),
                    if (activity.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        activity.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: palette.text3),
                      ),
                    ],
                    if (activity.isCheckin) ...[
                      const SizedBox(height: 6),
                      Text(
                        signed
                            ? '今日已签到 · 连签 $streak 天'
                            : '今日未签到 · 连签 $streak 天',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: signed ? AppColors.success : palette.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: palette.text3),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color, required this.soft});

  final String text;
  final Color color;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(6),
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
