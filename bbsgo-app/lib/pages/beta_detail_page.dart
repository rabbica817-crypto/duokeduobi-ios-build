import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../models/beta.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/avatar.dart';
import '../widgets/image_viewer.dart';
import '../widgets/state_views.dart';
import 'beta_submit_page.dart';

/// 众测反馈详情。
class BetaDetailPage extends StatefulWidget {
  const BetaDetailPage({super.key, required this.itemId});

  final String itemId;

  @override
  State<BetaDetailPage> createState() => _BetaDetailPageState();
}

class _BetaDetailPageState extends State<BetaDetailPage> {
  BetaItemDetail? _detail;
  BetaMeta _meta = BetaMeta.empty;
  BetaBootstrap? _boot;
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
      final results = await Future.wait([
        BetaApi.item(widget.itemId),
        BetaApi.bootstrap(),
      ]);
      if (!mounted) return;
      setState(() {
        _detail = results[0] as BetaItemDetail;
        _boot = results[1] as BetaBootstrap;
        _meta = _boot!.meta;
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
        _error = '反馈详情加载失败';
        _loading = false;
      });
    }
  }

  bool get _isAdmin => _boot?.isAdmin ?? false;

  bool get _isOwner {
    final me = Session.instance.user;
    final d = _detail;
    return me != null && d != null && me.id == d.brief.userId;
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 撤回自己的反馈（撤回后可点「修改」重新提交）。
  Future<void> _withdraw() async {
    final d = _detail;
    if (d == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('撤回这条反馈？'),
        content: const Text('撤回后其他人看不到它，你可以修改内容或项目后重新提交。已处理完毕的不能撤回。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('撤回')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      final updated = await BetaApi.withdraw(d.brief.id);
      if (!mounted) return;
      setState(() => _detail = updated);
      _toast('已撤回，可以修改后重新提交');
    } catch (e) {
      _toast(e is ApiException ? e.message : '撤回失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 修改（仅撤回状态）。
  Future<void> _edit() async {
    final d = _detail;
    if (d == null) return;
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => BetaSubmitPage(
          projects: _boot?.projects ?? const [],
          initialProjectId: d.brief.projectId,
          editItem: d,
        ),
      ),
    );
    if (ok == true) await _load();
  }

  /// 管理员回复。
  Future<void> _adminReply() async {
    final d = _detail;
    if (d == null || _busy) return;
    final controller = TextEditingController();
    final content = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('回复反馈人'),
        content: TextField(
          controller: controller,
          maxLines: 4,
          maxLength: 2000,
          autofocus: true,
          decoration: const InputDecoration(hintText: '写清楚处理情况 / 需要补充的信息'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isEmpty) return;
              Navigator.pop(ctx, text);
            },
            child: const Text('发送'),
          ),
        ],
      ),
    );
    if (content == null || content.isEmpty) return;
    setState(() => _busy = true);
    try {
      final updated = await BetaApi.adminReply(d.brief.id, content);
      if (!mounted) return;
      setState(() => _detail = updated);
      _toast('已回复并通知反馈人');
    } catch (e) {
      _toast(e is ApiException ? e.message : '回复失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 管理员积分操作：选档发放 / 改档 / 撤回，理由必填且公开。
  Future<void> _openPointsSheet() async {
    final d = _detail;
    if (d == null || _busy) return;
    // 返回 'LEVEL:<key>' 或 'REVOKE'
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final palette = AppPalette.of(ctx);
        return Container(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          ),
          padding: EdgeInsets.fromLTRB(16, 16, 16, bottomSafeInset(ctx) + 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '积分调整（当前 ${d.brief.reward} 分）',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: palette.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '选择定级会自动补发或扣回差额；每次调整都要填写理由并公开给用户。',
                style: TextStyle(fontSize: 12, color: palette.text3),
              ),
              const SizedBox(height: 12),
              for (final l in _meta.levels)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    onTap: () => Navigator.pop(ctx, 'LEVEL:${l.key}'),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: palette.surface2,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: palette.line),
                      ),
                      child: Row(
                        children: [
                          Text(l.emoji, style: const TextStyle(fontSize: 16)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              l.name,
                              style: TextStyle(fontSize: 13.5, color: palette.text),
                            ),
                          ),
                          Text(
                            '+${l.points}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: palette.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              InkWell(
                onTap: () => Navigator.pop(ctx, 'REVOKE'),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.danger.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    '撤回全部积分（归零）',
                    style: TextStyle(fontSize: 13.5, color: AppColors.danger),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (action == null) return;

    String? level;
    if (action == 'REVOKE') {
      level = '';
    } else if (action.startsWith('LEVEL:')) {
      level = action.substring(6);
    }

    final reason = await _askReason();
    if (reason == null) return;

    setState(() => _busy = true);
    try {
      await BetaApi.adminPoints(id: d.brief.id, level: level, reason: reason);
      await _load();
      _toast('积分已调整');
    } catch (e) {
      _toast(e is ApiException ? e.message : '调整失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askReason() async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('填写积分变动理由'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          maxLength: 300,
          autofocus: true,
          decoration: const InputDecoration(hintText: '至少 4 个字，会公开给反馈人'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.length < 4) return;
              Navigator.pop(ctx, text);
            },
            child: const Text('确认'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final detail = _detail;
    return AppScaffold(
      appBar: AppBar(
        title: const Text('反馈详情'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const LoadingRow(text: '正在加载')
            : _error != null
                ? ErrorState(message: _error!, onRetry: _load)
                : detail == null
                    ? const EmptyState(title: '反馈不存在')
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        children: [
                          _Header(detail: detail, meta: _meta),
                          const SizedBox(height: 12),
                          if (detail.content.isNotEmpty)
                            _Section(title: '问题描述', child: Text(detail.content)),
                          if (detail.steps.isNotEmpty)
                            _Section(title: '复现步骤', child: Text(detail.steps)),
                          if (detail.expect.isNotEmpty)
                            _Section(title: '期望结果', child: Text(detail.expect)),
                          if (detail.device.isNotEmpty)
                            _Section(title: '设备信息', child: Text(detail.device)),
                          if (detail.contact.isNotEmpty)
                            _Section(title: '联系方式', child: Text(detail.contact)),
                          if (detail.imageList.isNotEmpty) ...[
                            _SectionTitle('截图'),
                            const SizedBox(height: 8),
                            _ImageGrid(
                              urls: detail.imageList
                                  .map(ApiConfig.serviceMedia)
                                  .toList(),
                            ),
                          ],
                          if (detail.rewardNote.isNotEmpty)
                            _Section(title: '最近一次积分说明', child: Text(detail.rewardNote)),
                          if (detail.pointLogs.isNotEmpty) ...[
                            _SectionTitle('积分流水（公开）'),
                            const SizedBox(height: 8),
                            for (final pl in detail.pointLogs.reversed)
                              _PointLogRow(log: pl),
                          ],
                          if (detail.replies.isNotEmpty) ...[
                            _SectionTitle('管理员回复'),
                            const SizedBox(height: 8),
                            for (final r in detail.replies) _ReplyRow(reply: r),
                          ],
                          if (detail.logs.isNotEmpty) ...[
                            _SectionTitle('处理记录'),
                            const SizedBox(height: 8),
                            for (final log in detail.logs)
                              _LogRow(log: log, meta: _meta),
                          ],
                          _buildActions(detail, palette),
                          SizedBox(height: bottomSafeInset(context)),
                        ],
                      ),
      ),
    );
  }

  Widget _buildActions(BetaItemDetail detail, AppPalette palette) {
    final canWithdraw = _isOwner && detail.withdrawable;
    final canEdit = _isOwner && detail.brief.isWithdrawn;
    final showAdmin = _isAdmin;
    if (!canWithdraw && !canEdit && !showAdmin) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 22),
        Text(
          '操作',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: palette.text,
          ),
        ),
        const SizedBox(height: 10),
        if (canWithdraw)
          OutlinedButton(
            onPressed: _busy ? null : _withdraw,
            child: const Text('撤回并修改'),
          ),
        if (canEdit)
          FilledButton(
            onPressed: _busy ? null : _edit,
            child: const Text('修改并重新提交'),
          ),
        if (showAdmin) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : _adminReply,
                  child: const Text('回复'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : _openPointsSheet,
                  child: const Text('积分调整'),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.detail, required this.meta});

  final BetaItemDetail detail;
  final BetaMeta meta;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final brief = detail.brief;
    final stage = meta.stageOf(brief.stage);
    final level = meta.levelOf(brief.level);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            brief.title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: palette.text,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              UserAvatar(url: brief.avatar, name: brief.nickname, size: 28),
              const SizedBox(width: 8),
              Text(
                brief.nickname,
                style: TextStyle(fontSize: 13, color: palette.text2),
              ),
              const SizedBox(width: 8),
              Text(
                fullTime(brief.createTime),
                style: TextStyle(fontSize: 12, color: palette.text3),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Badge(
                text: brief.projectVisibility == 'private'
                    ? '🔒 ${brief.projectName}'
                    : brief.projectName,
                color: palette.text2,
                soft: palette.surface2,
              ),
              if (brief.isWithdrawn)
                _Badge(
                  text: '已撤回',
                  color: AppColors.warn,
                  soft: AppColors.warn.withValues(alpha: 0.12),
                ),
              _Badge(
                text: '${stage.emoji} ${stage.name}',
                color: palette.text2,
                soft: palette.surface2,
              ),
              if (level != null)
                _Badge(
                  text: '${level.emoji} ${level.name} · ${level.points} 分',
                  color: _levelColor(level.color),
                  soft: _levelColor(level.color).withValues(alpha: 0.12),
                ),
              if (brief.reward > 0)
                _Badge(
                  text: '+${brief.reward} 积分',
                  color: AppColors.success,
                  soft: AppColors.success.withValues(alpha: 0.12),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static Color _levelColor(String key) {
    switch (key) {
      case 'red':
        return const Color(0xFFD84343);
      case 'amber':
        return const Color(0xFFD98A00);
      case 'blue':
        return const Color(0xFF2B6FD8);
      case 'green':
        return const Color(0xFF2F9E6B);
      default:
        return const Color(0xFF8A8A93);
    }
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: palette.text,
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(title),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: DefaultTextStyle(
            style: TextStyle(
              fontSize: 14,
              height: 1.6,
              color: palette.text,
            ),
            child: child,
          ),
        ),
      ],
    );
  }
}

class _ImageGrid extends StatelessWidget {
  const _ImageGrid({required this.urls});

  final List<String> urls;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      children: [
        for (var i = 0; i < urls.length; i++)
          GestureDetector(
            onTap: () => showImageViewer(context, urls, initialIndex: i),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: CachedNetworkImage(
                imageUrl: urls[i],
                fit: BoxFit.cover,
                placeholder: (context, url) => Container(
                  color: palette.surface2,
                ),
                errorWidget: (context, url, error) => Container(
                  color: palette.surface2,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: palette.text3,
                    size: 22,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 一条积分流水（公开给用户看）。
class _PointLogRow extends StatelessWidget {
  const _PointLogRow({required this.log});

  final BetaPointLog log;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final positive = log.delta >= 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${positive ? '+' : ''}${log.delta}',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: positive ? AppColors.success : AppColors.danger,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  log.reason.isEmpty ? '积分调整' : log.reason,
                  style: TextStyle(fontSize: 13, color: palette.text),
                ),
                const SizedBox(height: 2),
                Text(
                  '${log.by} · ${fullTime(log.at)} · 余额 ${log.after}',
                  style: TextStyle(fontSize: 11, color: palette.text3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 管理员回复。
class _ReplyRow extends StatelessWidget {
  const _ReplyRow({required this.reply});

  final BetaReply reply;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                reply.nickname.isEmpty ? '管理员' : reply.nickname,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.primary,
                ),
              ),
              const Spacer(),
              Text(
                fullTime(reply.at),
                style: TextStyle(fontSize: 11, color: palette.text3),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            reply.content,
            style: TextStyle(fontSize: 13.5, height: 1.5, color: palette.text),
          ),
        ],
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.log, required this.meta});

  final BetaLog log;
  final BetaMeta meta;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final stage = meta.stageOf(log.stage);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 5),
            decoration: BoxDecoration(
              color: palette.primary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${stage.emoji} ${log.note.isNotEmpty ? log.note : stage.name}',
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: log.note.isNotEmpty ? palette.text : palette.text3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color, required this.soft});

  final String text;
  final Color color;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
