import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../models/checkin.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import 'login_page.dart';

/// 每日签到活动页（3.0.0 起进整包）。
///
/// 这里**只有签到**：签到、签到日历、补签卡、连签里程碑 ——
/// 投稿征集那类活动在产品上已经砍掉，不进 App，所以也没有提交入口。
///
/// 数据全部来自 /activity-api/checkin（GET 查状态 / POST 签到）和
/// /activity-api/makeup（补签），和网页版活动中心共用一套后端，
/// 换设备、换端都是同一个人、一天只记一次。
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key, this.formal = false});

  /// true = 正式服签到（正式积分）；false = 测试服签到。
  final bool formal;

  @override
  State<ActivityPage> createState() => ActivityPageState();
}

class ActivityPageState extends State<ActivityPage> {
  CheckinState? _checkin;
  bool _loading = false;
  bool _checking = false;
  bool _makingUp = false;
  String? _error;

  /// 日历正在看哪个月（默认本月）。
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    Session.instance.addListener(_onSessionChanged);
    reload();
  }

  @override
  void dispose() {
    Session.instance.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    setState(() {});
    reload();
  }

  Future<void> reload() async {
    if (!Session.instance.isLoggedIn) {
      if (!mounted) return;
      setState(() {
        _checkin = null;
        _error = null;
        _loading = false;
      });
      return;
    }
    if (mounted) {
      setState(() {
        _loading = _checkin == null;
        _error = null;
      });
    }
    try {
      final state = await ShopApi.checkinState(formal: widget.formal);
      if (!mounted) return;
      setState(() {
        _checkin = state;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '签到状态加载失败';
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

  Future<void> _openLogin() async {
    final ok = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (context) => const LoginPage()));
    if (ok == true && mounted) {
      _toast('登录成功');
      await reload();
    }
  }

  Future<void> _doCheckIn() async {
    if (_checking) return;
    final current = _checkin;
    if (current != null && current.signedToday) return;

    setState(() => _checking = true);
    try {
      final result = await ShopApi.checkin(formal: widget.formal);
      final detail = result.detail;
      final parts = <String>[];
      if (detail != null) {
        if (detail.gainedBase > 0) parts.add('+${detail.gainedBase}');
        if (detail.pctPoints > 0) parts.add('连签 +${detail.pctPoints}');
        if (detail.cards > 0) parts.add('补签卡 +${detail.cards}');
      }
      var message = parts.isEmpty ? '签到成功' : '签到成功 ${parts.join(' · ')}';
      if (detail?.double == true) message = '首签双倍！$message';
      if (detail != null && detail.rate.isNotEmpty && detail.rate != '100%') {
        message = '$message（按 ${detail.rate} 折算）';
      }
      _toast(message);
      await reload();
    } on ApiException catch (error) {
      _toast(error.message);
    } catch (_) {
      _toast('签到失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _doMakeup() async {
    if (_makingUp) return;
    final makeup = _checkin?.makeup;
    if (makeup == null || !makeup.canUse) return;

    final gap = makeup.gapDay;
    final gapLabel = _formatDayLabel(gap);
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('使用补签卡'),
        content: Text(
          '将补上 $gapLabel 的签到，连续签到天数会接续。\n'
          '本次使用后剩余 ${makeup.cards - 1} 张补签卡。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('再想想'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('补签'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;

    setState(() => _makingUp = true);
    try {
      final result = await ShopApi.makeup(formal: widget.formal);
      if (!mounted) return;
      _checkin = result.state;
      setState(() {});
      _toast('补签成功，已补上 ${_formatDayLabel(result.day)}');
    } on ApiException catch (error) {
      _toast(error.message);
    } catch (_) {
      _toast('补签失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _makingUp = false);
    }
  }

  String _formatDayLabel(String ymd) {
    if (ymd.length != 10) return ymd;
    final m = int.tryParse(ymd.substring(5, 7)) ?? 0;
    final d = int.tryParse(ymd.substring(8, 10)) ?? 0;
    if (m <= 0 || d <= 0) return ymd;
    return '$m月$d日';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AppScaffold(
      appBar: AppBar(
        title: Text(
          widget.formal
              ? '正式服签到'
              : (ApiConfig.testMode ? '测试服签到' : '每日签到'),
        ),
      ),
      body: !Session.instance.isLoggedIn
          ? _buildGuest(context, palette)
          : _buildBody(context, palette),
    );
  }

  Widget _buildGuest(BuildContext context, AppPalette palette) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(22, 36, 22, 36),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: softShadow(Theme.of(context).brightness),
          ),
          child: Column(
            children: [
              Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(
                  color: palette.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.calendar_today_rounded,
                  size: 30,
                  color: palette.primary,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '登录后参与每日签到',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: palette.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '每天签到领积分，连签还能拿额外奖励',
                style: TextStyle(fontSize: 13, color: palette.text3),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: 180,
                child: FilledButton(
                  onPressed: _openLogin,
                  child: const Text('登录 / 注册'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBody(BuildContext context, AppPalette palette) {
    if (_loading && _checkin == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_error != null) ...[
            _ErrorBar(message: _error!, onRetry: reload),
            const SizedBox(height: 12),
          ],
          _buildHero(context, palette),
          const SizedBox(height: 12),
          _buildCalendar(context, palette),
          const SizedBox(height: 12),
          _buildMakeupCard(context, palette),
          const SizedBox(height: 12),
          _buildMilestones(context, palette),
          const SizedBox(height: 12),
          _buildRules(context, palette),
          SizedBox(height: bottomSafeInset(context)),
        ],
      ),
    );
  }

  /// 顶部：连签天数 + 今日奖励 + 签到按钮。
  Widget _buildHero(BuildContext context, AppPalette palette) {
    final data = _checkin;
    final signed = data?.signedToday ?? false;
    final streak = data?.streak ?? 0;
    final base = data?.points ?? 100;
    final doubled = data?.doubleActive ?? false;
    final gain = doubled ? base * 2 : base;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: softShadow(Theme.of(context).brightness),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: signed
                      ? AppColors.success.withValues(alpha: 0.16)
                      : palette.primarySoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  signed ? Icons.check_rounded : Icons.calendar_today_rounded,
                  size: 24,
                  color: signed ? AppColors.success : palette.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '已连续签到 $streak 天',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: palette.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      signed
                          ? '今日已完成，明天继续'
                          : doubled
                          ? '今天还没人签，首签双倍奖励'
                          : '签到可得 +$gain 积分',
                      style: TextStyle(fontSize: 12.5, color: palette.text2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: (signed || _checking) ? null : _doCheckIn,
                  child: Text(
                    _checking
                        ? '签到中…'
                        : signed
                        ? '已签到'
                        : '签到 +$gain',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 签到日历（可前后切月，标记最近 90 天内的签到日）。
  Widget _buildCalendar(BuildContext context, AppPalette palette) {
    final data = _checkin;
    final signedDays = data?.days.toSet() ?? const <String>{};
    final now = DateTime.now();
    final todayStr = _ymd(now);
    final year = _month.year;
    final month = _month.month;
    final firstWeekday = DateTime(year, month, 1).weekday; // Mon=1..Sun=7
    final daysInMonth = DateTime(year, month + 1, 0).day;

    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: softShadow(Theme.of(context).brightness),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => setState(
                  () => _month = DateTime(year, month - 1),
                ),
                icon: const Icon(Icons.chevron_left_rounded),
                color: palette.text2,
              ),
              Expanded(
                child: Text(
                  '$year年$month月',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: palette.text,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => setState(
                  () => _month = DateTime(year, month + 1),
                ),
                icon: const Icon(Icons.chevron_right_rounded),
                color: palette.text2,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: weekdays
                .map(
                  (w) => Expanded(
                    child: Center(
                      child: Text(
                        w,
                        style: TextStyle(fontSize: 12, color: palette.text3),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 6),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              childAspectRatio: 1,
            ),
            itemCount: firstWeekday - 1 + daysInMonth,
            itemBuilder: (context, index) {
              final day = index - (firstWeekday - 1) + 1;
              if (day < 1 || day > daysInMonth) {
                return const SizedBox.shrink();
              }
              final date = DateTime(year, month, day);
              final dateStr = _ymd(date);
              final signed = signedDays.contains(dateStr);
              final isToday = dateStr == todayStr;
              final isFuture = date.isAfter(DateTime(now.year, now.month, now.day));

              return _DayCell(
                day: day,
                signed: signed,
                isToday: isToday,
                dimmed: isFuture,
              );
            },
          ),
        ],
      ),
    );
  }

  /// 补签卡：有几张、本月用了几张、能补哪天、补签按钮。
  Widget _buildMakeupCard(BuildContext context, AppPalette palette) {
    final makeup = _checkin?.makeup;
    if (makeup == null) {
      // 数据未加载时给个占位，加载后即使 0 张也展示，避免用户以为没有这个功能
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: softShadow(Theme.of(context).brightness),
        ),
        child: Row(
          children: [
            Icon(Icons.restore_rounded, color: palette.text3, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '补签卡 · 暂无',
                style: TextStyle(fontSize: 14, color: palette.text2),
              ),
            ),
          ],
        ),
      );
    }

    final canUse = makeup.canUse;
    final gap = makeup.gapDay;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: softShadow(Theme.of(context).brightness),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: palette.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.restore_rounded,
              color: palette.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '补签卡 · 剩余 ${makeup.cards} 张'
                  '${makeup.used > 0 ? '（本月已用 ${makeup.used}/${makeup.limit}）' : ''}',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: palette.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  gap.isNotEmpty
                      ? '缺口：${_formatDayLabel(gap)}'
                      : '暂无缺口',
                  style: TextStyle(fontSize: 12, color: palette.text3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: (canUse && !_makingUp) ? _doMakeup : null,
            child: Text(
              _makingUp
                  ? '补签中…'
                  : canUse
                      ? '补签'
                      : gap.isNotEmpty
                          ? '不可用'
                          : '无需补签',
            ),
          ),
        ],
      ),
    );
  }

  /// 连签里程碑。
  Widget _buildMilestones(BuildContext context, AppPalette palette) {
    final m = _checkin?.milestones;
    final list = <(String, String, IconData)>[
      ('连签 7 天', m != null && m.every7Pct > 0 ? '+${_trimPct(m.every7Pct)}% 积分' : '额外积分', Icons.local_fire_department_rounded),
      ('连签 15 天', m != null && m.every15Cards > 0 ? '补签卡 +${m.every15Cards}' : '补签卡', Icons.restore_rounded),
      ('连签 30 天', m != null && m.every30Pct > 0 ? '+${_trimPct(m.every30Pct)}% 积分' : '额外积分', Icons.emoji_events_rounded),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: softShadow(Theme.of(context).brightness),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '连签里程碑',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: palette.text,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: list.map((item) {
              final (label, reward, icon) = item;
              return Expanded(
                child: Column(
                  children: [
                    Icon(icon, color: palette.primary, size: 22),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      style: TextStyle(fontSize: 12, color: palette.text2),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      reward,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: palette.text3),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  /// 签到规则说明。
  Widget _buildRules(BuildContext context, AppPalette palette) {
    final data = _checkin;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: softShadow(Theme.of(context).brightness),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '签到规则',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: palette.text,
            ),
          ),
          const SizedBox(height: 8),
          _RuleLine('每天限签到一次，当日 0 点刷新', palette),
          _RuleLine('连签每满 7 天额外奖励积分', palette),
          _RuleLine('连签每满 15 天额外送补签卡', palette),
          _RuleLine('断签后可用补签卡接续', palette),
          if (data != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _StatPill(
                    label: '累计签到',
                    value: '${data.total} 天',
                    palette: palette,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatPill(
                    label: '今日签到',
                    value: '${data.todayCount} 人',
                    palette: palette,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatPill(
                    label: '总参与',
                    value: '${data.participants} 人',
                    palette: palette,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _trimPct(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toStringAsFixed(1);
  }

  static String _ymd(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }
}

/// 日历上的一个日期格。
class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.signed,
    required this.isToday,
    required this.dimmed,
  });

  final int day;
  final bool signed;
  final bool isToday;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final Color bg;
    final Color fg;
    if (signed) {
      bg = AppColors.success.withValues(alpha: 0.16);
      fg = AppColors.success;
    } else if (isToday) {
      bg = palette.primary;
      fg = Colors.white;
    } else {
      bg = Colors.transparent;
      fg = dimmed ? palette.text3 : palette.text;
    }

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: isToday && !signed
            ? Border.all(color: palette.primary, width: 1.4)
            : null,
      ),
      alignment: Alignment.center,
      child: Text(
        '$day',
        style: TextStyle(
          fontSize: 13,
          fontWeight: isToday || signed ? FontWeight.w600 : FontWeight.w400,
          color: fg,
        ),
      ),
    );
  }
}

class _ErrorBar extends StatelessWidget {
  const _ErrorBar({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 17, color: palette.text3),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: palette.text3),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}

class _RuleLine extends StatelessWidget {
  const _RuleLine(this.text, this.palette);

  final String text;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: palette.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12.5, color: palette.text2),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.palette,
  });

  final String label;
  final String value;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: palette.surface2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: palette.text,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 11, color: palette.text3)),
        ],
      ),
    );
  }
}
