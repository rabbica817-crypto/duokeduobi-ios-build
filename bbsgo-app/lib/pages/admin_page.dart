import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../models/beta.dart';
import '../models/json.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/user_badge.dart';
import 'admin_activity_tabs.dart';
import 'beta_detail_page.dart';

/// App 管理后台（仅 owner 可见）。
///
/// 三块内容：
///   1. 身份牌：发放 / 回收（你刚做的功能，原来只能用 curl）
///   2. 开关：好友总开关、App 入口、维护模式
///   3. 操作记录：最近的管理操作
///
/// **入口只有 owner 能看到**，判断由服务端 `/shop-api/whoami` 给出——
/// 不在客户端自己看 roles，因为服务端的判定还包含 config.admins 白名单，
/// 两边不一致会出现「看不到入口但能调接口」的割裂。
class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 12, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return AppScaffold(
      fullWidth: true,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
        title: const Text('管理后台'),
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
        bottom: TabBar(
          controller: _tabs,
          labelColor: palette.primary,
          unselectedLabelColor: palette.text3,
          indicatorColor: palette.primary,
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          unselectedLabelStyle: const TextStyle(fontSize: 13),
          isScrollable: true,
          tabs: const [
            Tab(text: '身份牌'),
            Tab(text: '众测'),
            Tab(text: '通知'),
            Tab(text: '开关'),
            Tab(text: '记录'),
            Tab(text: '商城'),
            Tab(text: '版本'),
            Tab(text: '运维'),
            Tab(text: '横幅'),
            Tab(text: '问卷'),
            Tab(text: '禁言'),
            Tab(text: '节日'),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: TabBarView(
          controller: _tabs,
          children: const [
            _BadgesTab(),
            _BetaTab(),
            _NotifyTab(),
            _SwitchesTab(),
            _AuditTab(),
            _ShopAdminTab(),
            _VersionAdminTab(),
            _OpsTab(),
            BannerAdminTab(),
            SurveyAdminTab(),
            MuteAdminTab(),
            FestivalDebugTab(),
          ],
        ),
      ),
    );
  }
}

/* ================= 身份牌 ================= */

class _BadgesTab extends StatefulWidget {
  const _BadgesTab();

  @override
  State<_BadgesTab> createState() => _BadgesTabState();
}

class _BadgesTabState extends State<_BadgesTab> {
  List<AdminBadgeRow> _list = const [];
  List<BadgeColorOption> _colors = const [];
  bool _loading = true;
  bool _busy = false;
  String? _msg;

  // 不再让管理员手输 ID —— 搜昵称，从列表里点选。
  // 手输 ID 太难用：管理员根本记不住谁是 u1 谁是 u2。
  final _search = TextEditingController();
  List<AdminUserRow> _found = const [];
  AdminUserRow? _picked;
  bool _searching = false;

  final _text = TextEditingController();
  final _emoji = TextEditingController();
  final _note = TextEditingController();
  String _color = 'blue';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _text.dispose();
    _emoji.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await ShopApi.adminBadges();
      if (!mounted) return;
      setState(() {
        _list = r.badges;
        _colors = r.colors;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _msg = e is ApiException ? e.message : '加载失败';
        _loading = false;
      });
    }
  }

  /// 按昵称搜人。空关键字也能搜（列出前 20 个），方便直接挑。
  Future<void> _doSearch() async {
    setState(() => _searching = true);
    try {
      final list = await ShopApi.searchUsers(_search.text.trim());
      if (!mounted) return;
      setState(() {
        _found = list;
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _msg = e is ApiException ? e.message : '搜索失败';
      });
    }
  }

  Future<void> _grant() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    if (_picked == null) {
      setState(() => _msg = '请先搜索并选择要发给谁');
      return;
    }
    if (_text.text.trim().isEmpty) {
      setState(() => _msg = '请填写牌子文字');
      return;
    }

    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      await ShopApi.grantBadge(
        userId: _picked!.idEncode,
        text: _text.text.trim(),
        emoji: _emoji.text.trim(),
        color: _color,
        note: _note.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _picked = null;
        _found = const [];
        _search.clear();
      });
      _text.clear();
      _emoji.clear();
      _note.clear();
      setState(() => _msg = '已发放');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = e is ApiException ? e.message : '发放失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke(AdminBadgeRow b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('回收身份牌'),
        content: Text('确定回收「${b.text}」？\n\n这会从该用户的牌子里永久删除。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('回收', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _busy = true);
    try {
      await ShopApi.revokeBadge(b.id);
      await _load();
      if (mounted) setState(() => _msg = '已回收');
    } catch (e) {
      if (mounted) setState(() => _msg = e is ApiException ? e.message : '回收失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    if (_loading) return const Center(child: CircularProgressIndicator());

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomSafeInset(context) + 32),
      children: [
        if (_msg != null) ...[
          _Banner(
            text: _msg!,
            ok: _msg!.startsWith('已'),
            palette: palette,
          ),
          const SizedBox(height: 12),
        ],

        Text(
          '发放身份牌',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: palette.text2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '用户可持有多块，但同一时刻只佩戴一块。文字最多 12 个字。',
          style: TextStyle(fontSize: 12, color: palette.text3),
        ),
        const SizedBox(height: 12),

        // 搜索选人：不再手输 ID。管理员记不住谁是 u1 谁是 u2。
        Text('发给谁', style: TextStyle(fontSize: 12, color: palette.text3)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                style: TextStyle(fontSize: 13.5, color: palette.text),
                decoration: InputDecoration(
                  hintText: '搜昵称或用户名',
                  hintStyle: TextStyle(fontSize: 13, color: palette.text3),
                  filled: true,
                  fillColor: palette.surface2,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: palette.line),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: palette.primary, width: 1.3),
                  ),
                ),
                onSubmitted: (_) => _doSearch(),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 42,
              child: FilledButton(
                onPressed: _searching ? null : _doSearch,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(_searching ? '搜…' : '搜索', style: const TextStyle(fontSize: 13)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // 选中的那个人
        if (_picked != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: palette.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.primary.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Icon(Icons.check_rounded, size: 16, color: palette.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '已选：',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.primary,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() => _picked = null),
                  child: Text('重选', style: TextStyle(fontSize: 12, color: palette.text3)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ] else if (_found.isNotEmpty) ...[
          Container(
            constraints: const BoxConstraints(maxHeight: 200),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.line),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: _found.length,
              separatorBuilder: (_, _) => Divider(height: 1, color: palette.line),
              itemBuilder: (context, i) {
                final u = _found[i];
                return InkWell(
                  onTap: () => setState(() {
                    _picked = u;
                    _found = const [];
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                u.display,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: palette.text,
                                ),
                              ),
                              if (u.username.isNotEmpty)
                                Text(
                                  '@',
                                  style: TextStyle(fontSize: 11, color: palette.text3),
                                ),
                            ],
                          ),
                        ),
                        Icon(Icons.info_outline_rounded, size: 14, color: palette.text3),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
        ] else ...[
          Text(
            '输入昵称搜索，或直接点搜索看前 20 个',
            style: TextStyle(fontSize: 11.5, color: palette.text3),
          ),
          const SizedBox(height: 8),
        ],

        Row(
          children: [
            Expanded(
              child: _Field(
                controller: _text,
                label: '牌子文字',
                hint: '例如 资深玩家',
                palette: palette,
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 92,
              child: _Field(
                controller: _emoji,
                label: 'Emoji',
                hint: '🔥',
                palette: palette,
              ),
            ),
          ],
        ),

        Text(
          '颜色',
          style: TextStyle(fontSize: 12, color: palette.text3),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in _colors)
              GestureDetector(
                onTap: () => setState(() => _color = c.key),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _color == c.key
                        ? (UserBadge.colorMap[c.key] ?? palette.primary).withValues(alpha: 0.14)
                        : palette.surface2,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _color == c.key
                          ? (UserBadge.colorMap[c.key] ?? palette.primary)
                          : palette.line,
                      width: _color == c.key ? 1.4 : 1,
                    ),
                  ),
                  child: Text(
                    '${c.emoji} ${c.label}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: _color == c.key ? FontWeight.w600 : FontWeight.w400,
                      color: _color == c.key
                          ? (UserBadge.colorMap[c.key] ?? palette.primary)
                          : palette.text2,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),

        _Field(controller: _note, label: '备注（可选）', hint: '只有管理员看得到', palette: palette),

        const SizedBox(height: 4),
        SizedBox(
          height: 46,
          child: FilledButton(
            onPressed: _busy ? null : _grant,
            style: FilledButton.styleFrom(
              backgroundColor: palette.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(_busy ? '处理中…' : '发放'),
          ),
        ),

        const SizedBox(height: 24),
        Text(
          '已发放（${_list.length}）',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: palette.text2,
          ),
        ),
        const SizedBox(height: 8),

        if (_list.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 28),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.line),
            ),
            child: Text(
              '还没有发过身份牌',
              style: TextStyle(fontSize: 13, color: palette.text3),
            ),
          )
        else
          for (final b in _list) ...[
            _BadgeAdminRow(
              badge: b,
              busy: _busy,
              palette: palette,
              onRevoke: () => _revoke(b),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class _BadgeAdminRow extends StatelessWidget {
  const _BadgeAdminRow({
    required this.badge,
    required this.busy,
    required this.palette,
    required this.onRevoke,
  });

  final AdminBadgeRow badge;
  final bool busy;
  final AppPalette palette;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final tint = UserBadge.colorMap[badge.color] ?? palette.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.line),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: tint.withValues(alpha: 0.35)),
            ),
            child: Text(
              badge.emoji.isEmpty ? badge.text : '${badge.emoji} ${badge.text}',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: tint),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  badge.userId,
                  style: TextStyle(fontSize: 12, color: palette.text2),
                ),
                if (badge.note.isNotEmpty)
                  Text(
                    badge.note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: palette.text3),
                  ),
              ],
            ),
          ),
          if (badge.worn)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '佩戴中',
                style: TextStyle(fontSize: 11, color: palette.primary),
              ),
            ),
          TextButton(
            onPressed: busy ? null : onRevoke,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.danger,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 32),
            ),
            child: const Text('回收', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
/* ================= 众测 ================= */

/// 众测管理：看反馈、流转阶段、定级发积分。
///
/// 这是站长最常用的管理操作之一——玩家报 bug，站长定级发分。
/// 原来只能在 Web 端做，手机上不方便。
class _BetaTab extends StatefulWidget {
  const _BetaTab();

  @override
  State<_BetaTab> createState() => _BetaTabState();
}

class _BetaTabState extends State<_BetaTab> {
  List<BetaItemBrief> _items = const [];
  BetaMeta? _meta;
  String _stageFilter = '';
  bool _loading = true;
  bool _busy = false;
  String? _msg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      // 先拿定级表（含分值），再拿列表
      final boot = await BetaApi.bootstrap();
      final r = await ShopApi.adminBetaList(stage: _stageFilter);
      if (!mounted) return;
      setState(() {
        _meta = boot.meta;
        _items = r.items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _msg = e is ApiException ? e.message : '加载失败';
        _loading = false;
      });
    }
  }

  /// 弹定级选择器，选定后发分。
  Future<void> _reward(BetaItemBrief item) async {
    final meta = _meta;
    if (meta == null) return;

    final level = await showModalBottomSheet<BetaLevel>(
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
                '定级并发积分',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: palette.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '选择档位后需填写公开理由；积分可反复调整或撤回。',
                style: TextStyle(fontSize: 12, color: palette.text3),
              ),
              const SizedBox(height: 14),
              for (final l in meta.levels)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    onTap: () => Navigator.pop(ctx, l),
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
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l.name,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: palette.text,
                                  ),
                                ),
                                if (l.desc.isNotEmpty)
                                  Text(
                                    l.desc,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 11, color: palette.text3),
                                  ),
                              ],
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
            ],
          ),
        );
      },
    );

    if (level == null) return;

    final reason = await _askPointsReason();
    if (reason == null) return;

    setState(() => _busy = true);
    try {
      final gained = await ShopApi.adminBetaReward(
        id: item.id,
        level: level.key,
        note: reason,
      );
      await _load();
      if (mounted) {
        setState(() => _msg = '已按「${level.name}」调整积分，实际到账 $gained 分');
      }
    } catch (e) {
      if (mounted) setState(() => _msg = e is ApiException ? e.message : '发分失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 改阶段（不能改成 done，那个要走发分/不发放）。
  Future<void> _setStage(BetaItemBrief item) async {
    final meta = _meta;
    if (meta == null) return;

    final stage = await showModalBottomSheet<BetaStage>(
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
                '改变处理阶段',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: palette.text,
                ),
              ),
              const SizedBox(height: 14),
              for (final s in meta.stages)
                if (s.key != 'done')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: () => Navigator.pop(ctx, s),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: item.stage == s.key
                              ? palette.primary.withValues(alpha: 0.1)
                              : palette.surface2,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: item.stage == s.key ? palette.primary : palette.line,
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(s.emoji, style: const TextStyle(fontSize: 15)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                s.name,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: palette.text,
                                ),
                              ),
                            ),
                            if (item.stage == s.key)
                              Icon(Icons.check_rounded, size: 16, color: palette.primary),
                          ],
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        );
      },
    );

    if (stage == null) return;
    setState(() => _busy = true);
    try {
      await ShopApi.adminBetaStage(item.id, stage.key);
      await _load();
      if (mounted) setState(() => _msg = '已改为「${stage.name}」');
    } catch (e) {
      if (mounted) setState(() => _msg = e is ApiException ? e.message : '操作失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 填写积分变动理由（公开给用户，至少 4 个字）。
  Future<String?> _askPointsReason() async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('填写积分理由'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          maxLength: 300,
          autofocus: true,
          decoration: const InputDecoration(hintText: '会公开给反馈人，至少 4 个字'),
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

  /// 打开详情页做回复 / 积分调整（详情页自带管理员操作）。
  Future<void> _openDetail(String id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => BetaDetailPage(itemId: id)),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    if (_loading) return const Center(child: CircularProgressIndicator());

    final meta = _meta;
    final stages = meta?.stages ?? const <BetaStage>[];

    return Column(
      children: [
        // 阶段筛选
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            children: [
              _Chip(
                label: '全部',
                active: _stageFilter.isEmpty,
                palette: palette,
                onTap: () {
                  setState(() => _stageFilter = '');
                  _load();
                },
              ),
              for (final s in stages)
                if (s.key != 'done')
                  _Chip(
                    label: '${s.emoji} ${s.name}',
                    active: _stageFilter == s.key,
                    palette: palette,
                    onTap: () {
                      setState(() => _stageFilter = s.key);
                      _load();
                    },
                  ),
              _Chip(
                label: '✅ 已处理',
                active: _stageFilter == 'done',
                palette: palette,
                onTap: () {
                  setState(() => _stageFilter = 'done');
                  _load();
                },
              ),
            ],
          ),
        ),

        if (_msg != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: _Banner(text: _msg!, ok: _msg!.startsWith('已'), palette: palette),
          ),

        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: _items.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 80),
                      Center(
                        child: Text(
                          '没有反馈',
                          style: TextStyle(fontSize: 13, color: palette.text3),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      8,
                      16,
                      bottomSafeInset(context) + 24,
                    ),
                    itemCount: _items.length,
                    itemBuilder: (context, i) {
                      final it = _items[i];
                      final isDone = it.stage == 'done';
                      final stageDef = stages.firstWhere(
                        (s) => s.key == it.stage,
                        orElse: () =>
                            const BetaStage(key: '', name: '未知', emoji: '❓'),
                      );

                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: palette.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    it.title.isEmpty ? '(无标题)' : it.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.surface2,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${stageDef.emoji} ${stageDef.name}',
                                    style: TextStyle(fontSize: 10.5, color: palette.text2),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    '${it.projectName} · ${it.nickname.isEmpty ? '匿名' : it.nickname}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 11.5, color: palette.text3),
                                  ),
                                ),
                                if (it.isWithdrawn) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    '已撤回',
                                    style: TextStyle(fontSize: 11, color: AppColors.warn),
                                  ),
                                ],
                                if (it.imagesCount > 0) ...[
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.remove_red_eye_outlined,
                                    size: 12,
                                    color: palette.text3,
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    '${it.imagesCount}',
                                    style: TextStyle(fontSize: 11, color: palette.text3),
                                  ),
                                ],
                                if (it.paid) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    '已发 ${it.reward} 分',
                                    style: TextStyle(fontSize: 11, color: palette.primary),
                                  ),
                                ],
                              ],
                            ),
                            if (!isDone) ...[
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: _busy ? null : () => _setStage(it),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: palette.text2,
                                        side: BorderSide(color: palette.line),
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(9),
                                        ),
                                      ),
                                      child: const Text('改阶段', style: TextStyle(fontSize: 12)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 2,
                                    child: FilledButton(
                                      onPressed: _busy ? null : () => _reward(it),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: palette.primary,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(9),
                                        ),
                                      ),
                                      child: const Text(
                                        '定级发积分',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 4),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: () => _openDetail(it.id),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text(
                                  '详情 / 回复 / 积分',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

/// 阶段筛选的小胶囊。
class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.active,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool active;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? palette.primary : palette.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? palette.primary : palette.line),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? Colors.white : palette.text2,
            ),
          ),
        ),
      ),
    );
  }
}


/* ================= 通知 ================= */

/// 管理员发通知。
///
/// 走的是众测通知同一条链路（/beta-api/notices），所以 App 的
/// NoticeWatcher 会自动把它弹成系统通知栏消息，不用另外接推送。
///
/// 已知限制：这是**本地轮询**。App 被划掉或进程被回收时收不到，
/// 要等下次打开才弹。要做到真正的「离线也能收」，得接厂商推送通道。
class _NotifyTab extends StatefulWidget {
  const _NotifyTab();

  @override
  State<_NotifyTab> createState() => _NotifyTabState();
}

class _NotifyTabState extends State<_NotifyTab> {
  final _title = TextEditingController();
  final _content = TextEditingController();
  final _search = TextEditingController();

  List<AdminUserRow> _found = const [];
  final List<AdminUserRow> _picked = [];
  bool _toAll = false;
  bool _searching = false;
  bool _busy = false;
  String? _msg;

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _doSearch() async {
    setState(() => _searching = true);
    try {
      final list = await ShopApi.searchUsers(_search.text.trim());
      if (!mounted) return;
      setState(() {
        _found = list;
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _msg = e is ApiException ? e.message : '搜索失败';
      });
    }
  }

  Future<void> _send() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();

    if (_title.text.trim().isEmpty) {
      setState(() => _msg = '请填写通知标题');
      return;
    }
    if (_content.text.trim().isEmpty) {
      setState(() => _msg = '请填写通知内容');
      return;
    }
    if (!_toAll && _picked.isEmpty) {
      setState(() => _msg = '请选择收件人，或勾选「发给所有人」');
      return;
    }

    // 群发要确认一次
    if (_toAll) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('确认群发'),
          content: const Text(
            '这会发给所有开通过商城的用户。\n\n'
            '每人都会收到一条系统通知，确定吗？',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('发送')),
          ],
        ),
      );
      if (ok != true) return;
    }

    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final sent = await ShopApi.adminNotify(
        title: _title.text.trim(),
        content: _content.text.trim(),
        // 注意传 id（数字主键），不是 idEncode。
        // 通知表 notices 的 userId 是 String(user.id)，
        // 传 idEncode 用户永远读不到自己的通知。
        userIds: _picked.map((u) => u.id).toList(),
        toAll: _toAll,
      );
      if (!mounted) return;
      _title.clear();
      _content.clear();
      setState(() {
        _picked.clear();
        _found = const [];
        _search.clear();
        _msg = '已发送给 $sent 人';
      });
    } catch (e) {
      if (mounted) setState(() => _msg = e is ApiException ? e.message : '发送失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomSafeInset(context) + 32),
      children: [
        if (_msg != null) ...[
          _Banner(text: _msg!, ok: _msg!.startsWith('已'), palette: palette),
          const SizedBox(height: 12),
        ],

        Text(
          '发送通知',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: palette.text2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '会以系统通知的形式出现在用户的手机上。'
          '用户下次打开 App 时收到（本地轮询，不是远程推送）。',
          style: TextStyle(fontSize: 12, height: 1.5, color: palette.text3),
        ),
        const SizedBox(height: 14),

        _Field(
          controller: _title,
          label: '标题',
          hint: '例如 感恩节活动开始啦',
          palette: palette,
        ),
        Text('内容', style: TextStyle(fontSize: 12, color: palette.text3)),
        const SizedBox(height: 4),
        TextField(
          controller: _content,
          maxLines: 4,
          style: TextStyle(fontSize: 13.5, color: palette.text),
          decoration: InputDecoration(
            hintText: '一句话说清，别太长——通知栏只显示前两行',
            hintStyle: TextStyle(fontSize: 13, color: palette.text3),
            filled: true,
            fillColor: palette.surface2,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: palette.primary, width: 1.3),
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 发给所有人
        InkWell(
          onTap: () => setState(() => _toAll = !_toAll),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: _toAll
                  ? palette.primary.withValues(alpha: 0.08)
                  : palette.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _toAll ? palette.primary : palette.line,
              ),
            ),
            child: Row(
              children: [
                // 用 check_rounded / close_rounded 代替 checkbox 图标：
                // 那两个不在 3.2.0 基线的 MaterialIcons 裁剪结果里，
                // 用了会让字体从 6540 涨到 6788 字节，补丁就发不出去了。
                Icon(
                  _toAll ? Icons.check_rounded : Icons.close_rounded,
                  size: 20,
                  color: _toAll ? palette.primary : palette.text3,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '发给所有人',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: _toAll ? palette.primary : palette.text,
                        ),
                      ),
                      Text(
                        '只发给开通过商城的用户（没进过商城的收不到）',
                        style: TextStyle(fontSize: 11, color: palette.text3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        if (!_toAll) ...[
          const SizedBox(height: 14),
          Text('收件人', style: TextStyle(fontSize: 12, color: palette.text3)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  style: TextStyle(fontSize: 13.5, color: palette.text),
                  decoration: InputDecoration(
                    hintText: '搜昵称或用户名',
                    hintStyle: TextStyle(fontSize: 13, color: palette.text3),
                    filled: true,
                    fillColor: palette.surface2,
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: palette.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: palette.primary, width: 1.3),
                    ),
                  ),
                  onSubmitted: (_) => _doSearch(),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 42,
                child: FilledButton(
                  onPressed: _searching ? null : _doSearch,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    _searching ? '搜…' : '搜索',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 已选的人
          if (_picked.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final u in _picked)
                  Chip(
                    label: Text(
                      u.display,
                      style: TextStyle(fontSize: 12, color: palette.primary),
                    ),
                    backgroundColor: palette.primary.withValues(alpha: 0.1),
                    side: BorderSide(color: palette.primary.withValues(alpha: 0.3)),
                    deleteIcon: Icon(Icons.close_rounded, size: 14, color: palette.primary),
                    onDeleted: () => setState(() => _picked.remove(u)),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),

          // 搜索结果
          if (_found.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 180),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: palette.line),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _found.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: palette.line),
                itemBuilder: (context, i) {
                  final u = _found[i];
                  final already = _picked.any((x) => x.idEncode == u.idEncode);
                  return InkWell(
                    onTap: already
                        ? null
                        : () => setState(() {
                              _picked.add(u);
                              _found = const [];
                            }),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              u.display,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: already ? palette.text3 : palette.text,
                              ),
                            ),
                          ),
                          if (already)
                            Text(
                              '已选',
                              style: TextStyle(fontSize: 11, color: palette.text3),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],

        const SizedBox(height: 20),
        SizedBox(
          height: 46,
          child: FilledButton(
            onPressed: _busy ? null : _send,
            style: FilledButton.styleFrom(
              backgroundColor: palette.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(_busy ? '发送中…' : '发送通知'),
          ),
        ),
      ],
    );
  }
}

/* ================= 开关 ================= */

class _SwitchesTab extends StatefulWidget {
  const _SwitchesTab();

  @override
  State<_SwitchesTab> createState() => _SwitchesTabState();
}

class _SwitchesTabState extends State<_SwitchesTab> {
  AdminSwitches? _state;
  bool _loading = true;
  bool _busy = false;
  String? _msg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await ShopApi.adminSwitches();
      if (!mounted) return;
      setState(() {
        _state = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _msg = e is ApiException ? e.message : '加载失败';
        _loading = false;
      });
    }
  }

  Future<void> _set(String key, bool value) async {
    // 打开维护模式影响全站，二次确认
    if (key == 'maintenance' && value) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('打开只读模式'),
          content: const Text('打开后除签到和浏览外，所有用户操作都会被拦截。\n\n确定吗？'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确定')),
          ],
        ),
      );
      if (ok != true) return;
    }

    setState(() => _busy = true);
    try {
      if (key == 'friend') await ShopApi.setFriendEnabled(value);
      if (key == 'appFriend') await ShopApi.setFriendAppEnabled(value);
      if (key == 'maintenance') await ShopApi.setMaintenance(value);
      await _load();
      if (mounted) setState(() => _msg = '已保存');
    } catch (e) {
      if (mounted) setState(() => _msg = e is ApiException ? e.message : '操作失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    if (_loading) return const Center(child: CircularProgressIndicator());
    final s = _state;
    if (s == null) {
      return Center(
        child: Text(_msg ?? '加载失败', style: TextStyle(color: palette.text3)),
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomSafeInset(context) + 32),
      children: [
        if (_msg != null) ...[
          _Banner(text: _msg!, ok: _msg!.startsWith('已'), palette: palette),
          const SizedBox(height: 12),
        ],
        _SwitchRow(
          label: '好友功能总开关',
          note: '关掉后 PC / 网页 / App 都看不到好友入口',
          value: s.friendEnabled,
          busy: _busy,
          palette: palette,
          onChanged: (v) => _set('friend', v),
        ),
        _SwitchRow(
          label: 'App 好友入口',
          note: '只影响 App，网页不受影响',
          value: s.appEnabled,
          busy: _busy || !s.friendEnabled,
          palette: palette,
          onChanged: (v) => _set('appFriend', v),
        ),
        _SwitchRow(
          label: '维护只读模式',
          note: s.maintenanceOn ? '维护中：用户只能签到和浏览' : '正常：所有操作可用',
          value: s.maintenanceOn,
          busy: _busy,
          palette: palette,
          onChanged: (v) => _set('maintenance', v),
        ),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.note,
    required this.value,
    required this.busy,
    required this.palette,
    required this.onChanged,
  });

  final String label;
  final String note;
  final bool value;
  final bool busy;
  final AppPalette palette;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: palette.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(note, style: TextStyle(fontSize: 11.5, color: palette.text3)),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: busy ? null : onChanged,
            activeThumbColor: palette.primary,
          ),
        ],
      ),
    );
  }
}

/* ================= 操作记录 ================= */

class _AuditTab extends StatefulWidget {
  const _AuditTab();

  @override
  State<_AuditTab> createState() => _AuditTabState();
}

class _AuditTabState extends State<_AuditTab> {
  List<AdminAuditRow> _list = const [];
  bool _loading = true;
  String? _msg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await ShopApi.adminAudit(100);
      if (!mounted) return;
      setState(() {
        _list = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _msg = e is ApiException ? e.message : '加载失败';
        _loading = false;
      });
    }
  }

  String _fmt(int ts) {
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.month)}-${p(d.day)} ${p(d.hour)}:${p(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    if (_loading) return const Center(child: CircularProgressIndicator());

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, bottomSafeInset(context) + 32),
        children: [
          if (_msg != null) ...[
            _Banner(text: _msg!, ok: false, palette: palette),
            const SizedBox(height: 12),
          ],
          if (_list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text('还没有记录', style: TextStyle(color: palette.text3)),
              ),
            )
          else
            for (final e in _list)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          e.module,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: palette.primary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            e.action,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: palette.text),
                          ),
                        ),
                        Text(
                          _fmt(e.at),
                          style: TextStyle(fontSize: 11, color: palette.text3),
                        ),
                      ],
                    ),
                    if (e.detail.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          e.detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: palette.text3),
                        ),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/* ================= 局部组件 ================= */

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.hint,
    required this.palette,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: palette.text3)),
          const SizedBox(height: 4),
          TextField(
            controller: controller,
            style: TextStyle(fontSize: 13.5, color: palette.text),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(fontSize: 13, color: palette.text3),
              filled: true,
              fillColor: palette.surface2,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: palette.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: palette.primary, width: 1.3),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.ok, required this.palette});

  final String text;
  final bool ok;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final c = ok ? palette.primary : AppColors.danger;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.3)),
      ),
      child: Text(text, style: TextStyle(fontSize: 12.5, color: c)),
    );
  }
}

/* ---------------- 商城管理 Tab ---------------- */

class _ShopAdminTab extends StatefulWidget {
  const _ShopAdminTab();

  @override
  State<_ShopAdminTab> createState() => _ShopAdminTabState();
}

class _ShopAdminTabState extends State<_ShopAdminTab>
    with SingleTickerProviderStateMixin {
  late final TabController _inner = TabController(length: 4, vsync: this);

  @override
  void dispose() {
    _inner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      children: [
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TabBar(
            controller: _inner,
            isScrollable: true,
            indicatorColor: palette.primary,
            labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            unselectedLabelStyle: const TextStyle(fontSize: 12.5),
            tabs: const [
              Tab(text: '商品'),
              Tab(text: '用户'),
              Tab(text: '等级'),
              Tab(text: '订单'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _inner,
            children: const [
              _ShopProductsSub(),
              _ShopUsersSub(),
              _ShopLevelSub(),
              _ShopOrdersSub(),
            ],
          ),
        ),
      ],
    );
  }
}

class _ShopProductsSub extends StatefulWidget {
  const _ShopProductsSub();

  @override
  State<_ShopProductsSub> createState() => _ShopProductsSubState();
}

class _ShopProductsSubState extends State<_ShopProductsSub> {
  List<dynamic> _items = [];
  bool _loading = true;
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
      final map = await ShopApi.adminProducts();
      final items = jList(map['products']);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _toggleShelf(String id, bool on) async {
    try {
      await ShopApi.adminProductShelf(id: id, action: on ? 'on' : 'off');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(on ? '已上架' : '已下架'), duration: const Duration(seconds: 1)),
      );
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  Future<void> _remove(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除商品'),
        content: const Text('确认删除？此操作不可撤销'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ShopApi.adminProductRemove(id);
      if (!mounted) return;
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: TextStyle(color: palette.text3)),
            TextButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    final list = _items.isEmpty
        ? Center(child: Text('还没商品，点右下角 + 添加', style: TextStyle(color: palette.text3)))
        : ListView.separated(
            itemCount: _items.length,
            separatorBuilder: (_, __) => const Divider(height: 0.5),
            itemBuilder: (ctx, i) {
              final item = _items[i] as Map<String, dynamic>;
              final onShelf = item['onShelf'] != false;
              final iconStr = item['icon'] ?? '🎁';
              return ListTile(
                dense: true,
                leading: Text(iconStr, style: const TextStyle(fontSize: 22)),
                title: Text(item['title'] ?? '', style: TextStyle(fontSize: 13, color: palette.text)),
                subtitle: Text(
                  '${item['price'] ?? 0} 分 · 商城${item['shopNo'] ?? 1} · ${onShelf ? '在售' : '已下架'}',
                  style: TextStyle(fontSize: 11, color: palette.text3),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      iconSize: 18,
                      tooltip: '编辑',
                      onPressed: () => _edit(item),
                      icon: const Icon(Icons.edit_outlined, color: Colors.blue),
                    ),
                    IconButton(
                      iconSize: 18,
                      tooltip: onShelf ? '下架' : '上架',
                      onPressed: () => _toggleShelf(item['id'].toString(), !onShelf),
                      icon: Icon(onShelf ? Icons.visibility_off_rounded : Icons.visibility_rounded, color: palette.text3),
                    ),
                    IconButton(
                      iconSize: 18,
                      tooltip: '删除',
                      onPressed: () => _remove(item['id'].toString()),
                      icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                    ),
                  ],
                ),
              );
            },
          );
    return Stack(
      children: [
        list,
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.small(
            heroTag: 'shop-product-add',
            onPressed: () => _edit(null),
            child: const Icon(Icons.add),
          ),
        ),
      ],
    );
  }

  Future<void> _edit(Map<String, dynamic>? product) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ProductEditDialog(product: product),
    );
    if (result == null) return;
    try {
      await ShopApi.adminProductSave(result);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存')));
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

class _ShopUsersSub extends StatefulWidget {
  const _ShopUsersSub();

  @override
  State<_ShopUsersSub> createState() => _ShopUsersSubState();
}

class _ShopUsersSubState extends State<_ShopUsersSub> {
  List<dynamic> _wallets = [];
  bool _loading = true;
  String? _error;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final map = await ShopApi.adminWallets();
      final wallets = jList(map['wallets']);
      if (!mounted) return;
      setState(() {
        _wallets = wallets;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _adjustPoints(int userId, int delta) async {
    final controller = TextEditingController(text: '0');
    final reasonController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(delta > 0 ? '加积分' : '扣积分'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '数量'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: reasonController,
              decoration: const InputDecoration(labelText: '原因'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认')),
        ],
      ),
    );
    if (ok != true) return;
    final n = int.tryParse(controller.text);
    if (n == null || n == 0) return;
    try {
      await ShopApi.adminPointsAdjust(
        userId: userId,
        mode: delta > 0 ? 'delta' : 'delta',
        value: delta > 0 ? n : -n,
        reason: reasonController.text.isEmpty ? '管理员调整' : reasonController.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已调整')),
      );
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: Text(_error!, style: TextStyle(color: palette.text3)));
    }
    return ListView.separated(
      itemCount: _wallets.length,
      separatorBuilder: (_, __) => const Divider(height: 0.5),
      itemBuilder: (ctx, i) {
        final w = _wallets[i] as Map<String, dynamic>;
        final userId = w['userId'] as int? ?? 0;
        return ListTile(
          dense: true,
          title: Text(
            w['nickname'] ?? w['username'] ?? '用户',
            style: TextStyle(fontSize: 13, color: palette.text),
          ),
          subtitle: Text(
            'Lv.${w['level'] ?? 0} · ${w['points'] ?? 0} 分',
            style: TextStyle(fontSize: 11, color: palette.text3),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                iconSize: 18,
                tooltip: '加',
                onPressed: () => _adjustPoints(userId, 1),
                icon: const Icon(Icons.add_circle_outline),
              ),
              IconButton(
                iconSize: 18,
                tooltip: '扣',
                onPressed: () => _adjustPoints(userId, -1),
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ShopLevelSub extends StatefulWidget {
  const _ShopLevelSub();

  @override
  State<_ShopLevelSub> createState() => _ShopLevelSubState();
}

class _ShopLevelSubState extends State<_ShopLevelSub> {
  Map<String, dynamic> _data = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await ShopApi.adminLevel();
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } on ApiException {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    final leaderboard = _data['list'];
    final rows = leaderboard is List ? leaderboard : <dynamic>[];
    final leveling = _data['leveling'] ?? {};
    return ListView(
      children: [
        _LevelRulesPanel(
          data: {..._data, 'leveling': leveling, 'makeupMonthlyLimit': _data['makeupMonthlyLimit']},
          onSave: (body) async {
            await ShopApi.adminConfig(body);
          },
        ),
        ...rows.asMap().entries.map((entry) {
          final i = entry.key;
          final r = entry.value as Map<String, dynamic>;
          return ListTile(
            dense: true,
            leading: Container(
              width: 28,
              alignment: Alignment.center,
              child: Text('${i + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: palette.text3)),
            ),
            title: Text(r['nickname'] ?? r['username'] ?? '', style: TextStyle(fontSize: 13, color: palette.text)),
            subtitle: Text('Lv.${r['level'] ?? 0} · ${r['exp'] ?? 0} exp · ${r['points'] ?? 0} 分', style: TextStyle(fontSize: 11, color: palette.text3)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  iconSize: 18,
                  tooltip: '调经验',
                  onPressed: () => _adjustExp(r),
                  icon: const Icon(Icons.add_circle_outline_rounded, color: Colors.orange),
                ),
                IconButton(
                  iconSize: 18,
                  tooltip: '补签卡',
                  onPressed: () => _adjustMakeup(r),
                  icon: const Icon(Icons.event_repeat_outlined, color: Colors.purple),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Future<void> _adjustExp(Map<String, dynamic> row) async {
    final controller = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('调经验 · ${row['nickname'] ?? row['username']}'),
        content: TextField(controller: controller, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '增减(负数减少)')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认'))],
      ),
    );
    if (ok != true) return;
    final n = int.tryParse(controller.text);
    if (n == null || n == 0) return;
    try {
      await ShopApi.adminLevelAdjust(userId: row['userId'], mode: 'add', value: n);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已调整')));
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _adjustMakeup(Map<String, dynamic> row) async {
    final controller = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('补签卡 · ${row['nickname'] ?? row['username']}'),
        content: TextField(controller: controller, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '设为几张')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认'))],
      ),
    );
    if (ok != true) return;
    final n = int.tryParse(controller.text);
    if (n == null) return;
    try {
      await ShopApi.adminMakeupAdjust(userId: row['userId'], cards: n);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已调整')));
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

class _ShopOrdersSub extends StatefulWidget {
  const _ShopOrdersSub();

  @override
  State<_ShopOrdersSub> createState() => _ShopOrdersSubState();
}

class _ShopOrdersSubState extends State<_ShopOrdersSub> {
  List<dynamic> _orders = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final map = await ShopApi.adminOrders();
      final items = jList(map['orders']);
      if (!mounted) return;
      setState(() {
        _orders = items;
        _loading = false;
      });
    } on ApiException {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _deliver(String id) async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('发货'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: '物流单号'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('发货')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ShopApi.adminOrderDeliver(id: id, tracking: controller.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已发货')));
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_orders.isEmpty) {
      return Center(child: Text('暂无订单', style: TextStyle(color: palette.text3)));
    }
    return ListView.separated(
      itemCount: _orders.length,
      separatorBuilder: (_, __) => const Divider(height: 0.5),
      itemBuilder: (ctx, i) {
        final o = _orders[i] as Map<String, dynamic>;
        final status = o['status'] ?? '';
        final deliver = o['deliverStatus'] ?? 'none';
        final id = o['id'] ?? '';
        final needDeliver = status == 'pending' && (deliver == 'none' || deliver == 'pending');
        final canCancel = status == 'pending';
        return ListTile(
          dense: true,
          title: Text(
            o['title'] ?? '',
            style: TextStyle(fontSize: 13, color: palette.text),
          ),
          subtitle: Text(
            '${o['nickname'] ?? ''} · ${o['points'] ?? 0} 分 · 订单$status · 发货$deliver',
            style: TextStyle(fontSize: 11, color: palette.text3),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (needDeliver)
                TextButton(onPressed: () => _deliver(id.toString()), child: const Text('发货')),
              if (canCancel)
                TextButton(
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('取消订单'),
                        content: const Text('积分将退回用户钱包。确认取消？'),
                        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('否')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('取消并退款'))],
                      ),
                    );
                    if (ok != true) return;
                    try {
                      await ShopApi.adminOrderStatus(id: id.toString(), status: 'cancel');
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已取消并退款')));
                      await _load();
                    } on ApiException catch (e) {
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
                    }
                  },
                  child: const Text('取消退款', style: TextStyle(color: AppColors.danger)),
                ),
            ],
          ),
        );
      },
    );
  }
}

/* ---------------- 版本管理 Tab ---------------- */

class _VersionAdminTab extends StatefulWidget {
  const _VersionAdminTab();

  @override
  State<_VersionAdminTab> createState() => _VersionAdminTabState();
}

class _VersionAdminTabState extends State<_VersionAdminTab>
    with SingleTickerProviderStateMixin {
  late final TabController _inner = TabController(length: 2, vsync: this);

  @override
  void dispose() {
    _inner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      children: [
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TabBar(
            controller: _inner,
            isScrollable: true,
            indicatorColor: palette.primary,
            labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            unselectedLabelStyle: const TextStyle(fontSize: 12.5),
            tabs: const [
              Tab(text: '版本列表'),
              Tab(text: '差分包'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _inner,
            children: const [
              _VersionListSub(),
              _DiffListSub(),
            ],
          ),
        ),
      ],
    );
  }
}

class _VersionListSub extends StatefulWidget {
  const _VersionListSub();

  @override
  State<_VersionListSub> createState() => _VersionListSubState();
}

class _VersionListSubState extends State<_VersionListSub> {
  List<dynamic> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final map = await DownloadApi.adminList();
      final items = jList(map['versions']);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on ApiException {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _togglePublish(String id, bool published) async {
    try {
      await DownloadApi.adminVersionPublish(id: id, published: !published);
      if (!mounted) return;
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _remove(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除版本'),
        content: const Text('确认删除？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DownloadApi.adminVersionRemove(id);
      if (!mounted) return;
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _saveVersion(Map<String, dynamic> body) async {
    await DownloadApi.adminVersionSave(body);
  }

  Future<void> _edit(Map<String, dynamic>? version) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _VersionEditDialog(version: version),
    );
    if (result == null) return;
    try {
      await _saveVersion(result);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存')));
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    final list = _items.isEmpty
        ? Center(child: Text('暂无版本，点右下角 + 添加', style: TextStyle(color: palette.text3)))
        : ListView.separated(
            itemCount: _items.length,
            separatorBuilder: (_, __) => const Divider(height: 0.5),
            itemBuilder: (ctx, i) {
              final v = _items[i] as Map<String, dynamic>;
              final published = v['published'] != false;
              final force = v['force'] == true;
              return ListTile(
                dense: true,
                title: Text(
                  v['version'] ?? '',
                  style: TextStyle(fontSize: 13, color: palette.text),
                ),
                subtitle: Text(
                  '${v['channel'] ?? ''} · ${v['platform'] ?? ''} · ${published ? '已发布' : '草稿'}${force ? ' · 强制' : ''}',
                  style: TextStyle(fontSize: 11, color: palette.text3),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      iconSize: 18,
                      tooltip: '编辑',
                      onPressed: () => _edit(v),
                      icon: const Icon(Icons.edit_outlined, color: Colors.blue),
                    ),
                    IconButton(
                      iconSize: 18,
                      tooltip: published ? '取消发布' : '发布',
                      onPressed: () => _togglePublish(v['id'].toString(), published),
                      icon: Icon(published ? Icons.visibility_off_rounded : Icons.visibility_rounded, color: palette.text3),
                    ),
                    IconButton(
                      iconSize: 18,
                      tooltip: '删除',
                      onPressed: () => _remove(v['id'].toString()),
                      icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                    ),
                  ],
                ),
              );
            },
          );
    return Stack(
      children: [
        list,
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.small(
            heroTag: 'shop-version-add',
            onPressed: () => _edit(null),
            child: const Icon(Icons.add),
          ),
        ),
      ],
    );
  }
}

class _DiffListSub extends StatefulWidget {
  const _DiffListSub();

  @override
  State<_DiffListSub> createState() => _DiffListSubState();
}

class _DiffListSubState extends State<_DiffListSub> {
  List<dynamic> _diffs = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final map = await DownloadApi.adminDiffList();
      final items = jList(map['diffs']);
      if (!mounted) return;
      setState(() {
        _diffs = items;
        _loading = false;
      });
    } on ApiException {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_diffs.isEmpty) {
      return Center(child: Text('暂无差分包', style: TextStyle(color: palette.text3)));
    }
    return ListView.separated(
      itemCount: _diffs.length,
      separatorBuilder: (_, __) => const Divider(height: 0.5),
      itemBuilder: (ctx, i) {
        final d = _diffs[i] as Map<String, dynamic>;
        return ListTile(
          dense: true,
          leading: const Icon(Icons.swap_horiz_rounded, size: 20),
          title: Text(
            '${d['fromBuild'] ?? ''} → ${d['toBuild'] ?? ''}',
            style: TextStyle(fontSize: 13, color: palette.text),
          ),
          subtitle: Text(
            '${(d['bytes'] ?? 0) ~/ 1024} KB',
            style: TextStyle(fontSize: 11, color: palette.text3),
          ),
        );
      },
    );
  }
}

/* =======================================================
 * 商品编辑 Dialog
 * ======================================================= */

class _ProductEditDialog extends StatefulWidget {
  final Map<String, dynamic>? product;
  const _ProductEditDialog({this.product});

  @override
  State<_ProductEditDialog> createState() => _ProductEditDialogState();
}

class _ProductEditDialogState extends State<_ProductEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _desc;
  late final TextEditingController _price;
  late final TextEditingController _stock;
  late final TextEditingController _icon;
  late final TextEditingController _image;
  late final TextEditingController _unit;
  late final TextEditingController _sort;
  late final TextEditingController _monthlyLimit;
  late final TextEditingController _note;
  int _shopNo = 1;
  String _kind = 'normal';
  bool _onShelf = true;
  bool _needGameId = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _title = TextEditingController(text: p?['title'] ?? '');
    _desc = TextEditingController(text: p?['desc'] ?? '');
    _price = TextEditingController(text: (p?['price'] ?? 0).toString());
    _stock = TextEditingController(text: (p?['stock'] ?? -1).toString());
    _icon = TextEditingController(text: p?['icon'] ?? '🎁');
    _image = TextEditingController(text: p?['image'] ?? '');
    _unit = TextEditingController(text: p?['unit'] ?? '个');
    _sort = TextEditingController(text: (p?['sort'] ?? 1).toString());
    _monthlyLimit = TextEditingController(text: (p?['monthlyLimit'] ?? 0).toString());
    _note = TextEditingController(text: p?['note'] ?? '');
    _shopNo = (p?['shopNo'] ?? 1) as int;
    _kind = p?['kind'] == 'makeupCard' ? 'makeupCard' : 'normal';
    _onShelf = p?['onShelf'] != false;
    _needGameId = p?['needGameId'] == true;
  }

  @override
  void dispose() {
    for (final c in [_title, _desc, _price, _stock, _icon, _image, _unit, _sort, _monthlyLimit, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.product == null ? '新商品' : '编辑商品'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(controller: _title, decoration: const InputDecoration(labelText: '名称'), validator: (v) => v!.isEmpty ? '必填' : null),
              TextFormField(controller: _desc, decoration: const InputDecoration(labelText: '描述'), maxLines: 2),
              Row(
                children: [
                  Expanded(child: TextFormField(controller: _price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '价格(分)'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(controller: _stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '库存(-1不限)'))),
                ],
              ),
              Row(
                children: [
                  Expanded(child: TextFormField(controller: _icon, decoration: const InputDecoration(labelText: '图标emoji'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(controller: _unit, decoration: const InputDecoration(labelText: '单位'))),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: _shopNo,
                      items: const [DropdownMenuItem(value: 1, child: Text('一号商城')), DropdownMenuItem(value: 2, child: Text('二号商城')), DropdownMenuItem(value: 3, child: Text('三号商城')), DropdownMenuItem(value: 4, child: Text('四号商城'))],
                      onChanged: (v) => setState(() => _shopNo = v!),
                      decoration: const InputDecoration(labelText: '所属商城'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _kind,
                      items: const [DropdownMenuItem(value: 'normal', child: Text('普通商品')), DropdownMenuItem(value: 'makeupCard', child: Text('补签卡'))],
                      onChanged: (v) => setState(() => _kind = v!),
                      decoration: const InputDecoration(labelText: '类型'),
                    ),
                  ),
                ],
              ),
              TextFormField(controller: _image, decoration: const InputDecoration(labelText: '图片URL'), maxLines: 1),
              TextFormField(controller: _note, decoration: const InputDecoration(labelText: '备注'), maxLines: 2),
              Row(
                children: [
                  Expanded(child: TextFormField(controller: _monthlyLimit, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '月限购'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(controller: _sort, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '排序'))),
                ],
              ),
              SwitchListTile(title: const Text('需要游戏ID'), value: _needGameId, onChanged: (v) => setState(() => _needGameId = v)),
              SwitchListTile(title: const Text('立即上架'), value: _onShelf, onChanged: (v) => setState(() => _onShelf = v)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              final body = <String, dynamic>{
                'title': _title.text.trim(),
                'desc': _desc.text.trim(),
                'price': int.tryParse(_price.text) ?? 0,
                'stock': int.tryParse(_stock.text) ?? -1,
                'icon': _icon.text.trim().isEmpty ? '🎁' : _icon.text.trim(),
                'image': _image.text.trim(),
                'unit': _unit.text.trim().isEmpty ? '个' : _unit.text.trim(),
                'shopNo': _shopNo,
                'kind': _kind,
                'needGameId': _needGameId,
                'monthlyLimit': int.tryParse(_monthlyLimit.text) ?? 0,
                'sort': int.tryParse(_sort.text) ?? 1,
                'note': _note.text.trim(),
                'onShelf': _onShelf,
              };
              final id = widget.product?['id'];
              if (id != null) body['id'] = id;
              Navigator.pop(context, body);
            }
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/* =======================================================
 * 等级规则配置 Widget
 * ======================================================= */

class _LevelRulesPanel extends StatefulWidget {
  final Map<String, dynamic> data;
  final Future<void> Function(Map<String, dynamic> body) onSave;
  const _LevelRulesPanel({required this.data, required this.onSave});

  @override
  State<_LevelRulesPanel> createState() => _LevelRulesPanelState();
}

class _LevelRulesPanelState extends State<_LevelRulesPanel> {
  late bool _enabled;
  late final TextEditingController _decayDays;
  late final TextEditingController _decayPct;
  late final TextEditingController _makeupLimit;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.data['leveling'] ?? widget.data['config'] ?? {};
    final leveling = cfg is Map ? cfg : <String, dynamic>{};
    _enabled = leveling['enabled'] == true;
    _decayDays = TextEditingController(text: (leveling['decayDays'] ?? 30).toString());
    _decayPct = TextEditingController(text: (leveling['decayPercent'] ?? 10).toString());
    _makeupLimit = TextEditingController(text: ((widget.data['makeupMonthlyLimit'] ?? cfg['makeupMonthlyLimit'] ?? 2)).toString());
  }

  @override
  void dispose() {
    _decayDays.dispose();
    _decayPct.dispose();
    _makeupLimit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('等级规则', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.text)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: SwitchListTile(title: const Text('经验衰减'), value: _enabled, onChanged: (v) => setState(() => _enabled = v), contentPadding: EdgeInsets.zero)),
            ],
          ),
          Row(
            children: [
              Expanded(child: TextField(controller: _decayDays, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '衰减周期(天)', isDense: true))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _decayPct, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '降低%', isDense: true))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _makeupLimit, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '补签卡月上限', isDense: true))),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonal(
              onPressed: _saving
                  ? null
                  : () async {
                      setState(() => _saving = true);
                      try {
                        await widget.onSave({
                          'makeupMonthlyLimit': int.tryParse(_makeupLimit.text) ?? 2,
                          'leveling': {
                            'enabled': _enabled,
                            'decayDays': int.tryParse(_decayDays.text) ?? 30,
                            'decayPercent': int.tryParse(_decayPct.text) ?? 10,
                          },
                        });
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存')));
                      } catch (e) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('保存失败: $e')));
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    },
              child: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('保存规则'),
            ),
          ),
        ],
      ),
    );
  }
}

/* =======================================================
 * 版本编辑 Dialog
 * ======================================================= */

class _VersionEditDialog extends StatefulWidget {
  final Map<String, dynamic>? version;
  const _VersionEditDialog({this.version});

  @override
  State<_VersionEditDialog> createState() => _VersionEditDialogState();
}

class _VersionEditDialogState extends State<_VersionEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _v;
  late final TextEditingController _url;
  late final TextEditingController _bytes;
  late final TextEditingController _note;
  late final TextEditingController _channel;
  late final TextEditingController _platform;
  bool _published = true;
  bool _force = false;

  @override
  void initState() {
    super.initState();
    final v = widget.version;
    _v = TextEditingController(text: v?['version'] ?? '');
    _url = TextEditingController(text: v?['url'] ?? '');
    _bytes = TextEditingController(text: (v?['bytes'] ?? 0).toString());
    _note = TextEditingController(text: v?['note'] ?? '');
    _channel = TextEditingController(text: v?['channel'] ?? 'release');
    _platform = TextEditingController(text: v?['platform'] ?? 'android');
    _published = v?['published'] != false;
    _force = v?['force'] == true;
  }

  @override
  void dispose() {
    for (final c in [_v, _url, _bytes, _note, _channel, _platform]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.version == null ? '新版本' : '编辑版本'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(controller: _v, decoration: const InputDecoration(labelText: '版本号'), validator: (v) => v!.isEmpty ? '必填' : null),
              TextFormField(controller: _channel, decoration: const InputDecoration(labelText: '渠道(release/beta)')),
              TextFormField(controller: _platform, decoration: const InputDecoration(labelText: '平台(android/pc)')),
              TextFormField(controller: _url, decoration: const InputDecoration(labelText: '下载链接'), maxLines: 2),
              TextFormField(controller: _bytes, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '文件大小(bytes)')),
              TextFormField(controller: _note, decoration: const InputDecoration(labelText: '更新说明'), maxLines: 3),
              SwitchListTile(title: const Text('强制更新'), value: _force, onChanged: (v) => setState(() => _force = v)),
              SwitchListTile(title: const Text('立即上架'), value: _published, onChanged: (v) => setState(() => _published = v)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              final body = <String, dynamic>{
                'version': _v.text.trim(),
                'channel': _channel.text.trim().isEmpty ? 'release' : _channel.text.trim(),
                'platform': _platform.text.trim().isEmpty ? 'android' : _platform.text.trim(),
                'url': _url.text.trim(),
                'bytes': int.tryParse(_bytes.text) ?? 0,
                'note': _note.text.trim(),
                'force': _force,
                'published': _published,
              };
              final id = widget.version?['id'];
              if (id != null) body['id'] = id;
              Navigator.pop(context, body);
            }
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/* ================= 运维 Tab ================= */

class _OpsTab extends StatefulWidget {
  const _OpsTab();

  @override
  State<_OpsTab> createState() => _OpsTabState();
}

class _OpsTabState extends State<_OpsTab> {
  bool _loading = false;
  String? _err;

  Map<String, dynamic> _status = const {};
  List<Map<String, dynamic>> _backups = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _err = null; });
    try {
      final s = await ShopApi.opsStatus();
      final list = await ShopApi.opsBackups();
      setState(() {
        _status = s;
        _backups = list.whereType<Map<String, dynamic>>().toList();
      });
    } catch (e) {
      setState(() { _err = e.toString(); });
    } finally {
      if (mounted) setState(() { _loading = false; });
    }
  }

  Future<void> _manualBackup() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('立即备份？'),
        content: const Text('会把整个 bbsgo-web 目录压成 zip 存到 backup/。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true), child: const Text('开始备份')),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() { _loading = true; _err = null; });
    try {
      final r = await ShopApi.opsBackup();
      if (!mounted) return;
      final skipped = r['skipped'] == true;
      final name = r['name'];
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(skipped
            ? '内容没变化，跳过这次备份'
            : '✅ 备份完成：$name'),
      ));
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('备份失败：$e')));
    } finally {
      if (mounted) setState(() { _loading = false; });
    }
  }

  Future<void> _restore(String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('⚠️ 回档到这个备份？'),
        content: Text(
          '$name\n\n这会把代码恢复到备份时的状态。data/ 绝对不会被覆盖。\n建议先做一次"立即备份"再回档。',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('确认回档'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() { _loading = true; });
    try {
      final r = await ShopApi.opsRestore(name: name);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('✅ 回档完成（恢复 ${r['restored'] ?? '?'} 个文件），建议立即重启'),
      ));
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('❌ 回档失败：$e')));
    } finally {
      if (mounted) setState(() { _loading = false; });
    }
  }

  Future<void> _restart() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('⚠️ 重启后端？'),
        content: const Text('后端进程会退出并由新 cmd 窗口拉起 start:all。App 暂时不可用约 5-10 秒。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.orange),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('确认重启'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() { _loading = true; });
    try {
      final r = await ShopApi.opsRestart();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('✅ ${r['message'] ?? '重启指令已发送'}'),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('重启指令已发出，后端正在重启中...'),
      ));
    }
    await Future.delayed(const Duration(seconds: 4));
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final intervalLabel = _status['intervalLabel'] ?? '--';
    final running = _status['running'] == true;
    final backupDir = _status['backupDir'] ?? 'backup';
    final lastBackupAt = _status['lastBackupAt'] as int?;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.backup_outlined, color: palette.primary, size: 20),
                    const SizedBox(width: 8),
                    Text('定时备份', style: TextStyle(fontWeight: FontWeight.w600, color: palette.text)),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: running ? Colors.green.withValues(alpha: 0.15) : Colors.grey.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        running ? '运行中' : '已停止',
                        style: TextStyle(
                            fontSize: 12,
                            color: running ? Colors.green : Colors.grey,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _kvs([
                  ('当前间隔', intervalLabel),
                  ('备份目录', backupDir),
                  ('上次备份', lastBackupAt != null
                      ? _fmtTime(lastBackupAt)
                      : '还没备份过'),
                ], palette),
              ],
            ),
          ),

          const SizedBox(height: 14),

          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _loading ? null : _manualBackup,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('立即备份'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _loading ? null : _refresh,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('刷新'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _loading ? null : _restart,
              style: FilledButton.styleFrom(backgroundColor: Colors.orange),
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('🔄 重启后端'),
            ),
          ),

          if (_err != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('❌ $_err', style: const TextStyle(color: Colors.red)),
            ),
          ],

          const SizedBox(height: 18),

          Row(
            children: [
              Text('备份列表',
                  style: TextStyle(
                      fontWeight: FontWeight.w600, color: palette.text)),
              const SizedBox(width: 8),
              Text('(${_backups.length} 份，最多保留 30)',
                  style: TextStyle(fontSize: 12, color: palette.text3)),
            ],
          ),
          const SizedBox(height: 8),

          if (_backups.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.line),
              ),
              child: Text('还没有备份，点上面的「立即备份」来一份',
                  style: TextStyle(color: palette.text3)),
            )
          else
            ..._backups.map((b) {
              final name = b['name'] ?? '';
              final sizeLabel = b['sizeLabel'] ?? '--';
              final timeLabel = b['timeLabel'] ?? '';
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.line),
                ),
                child: Row(
                  children: [
                    Icon(Icons.archive_outlined, color: palette.primary, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name,
                              style: TextStyle(
                                  fontWeight: FontWeight.w500,
                                  color: palette.text,
                                  fontSize: 13)),
                          const SizedBox(height: 3),
                          Text('$sizeLabel  ·  $timeLabel',
                              style: TextStyle(fontSize: 12, color: palette.text3)),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      onPressed: _loading ? null : () => _restore(name),
                      style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red,
                          side: const BorderSide(color: Colors.red)),
                      child: const Text('回档', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              );
            }),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _kvs(List<(String, String)> items, AppPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items.map((p) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 70,
                  child: Text(p.$1,
                      style: TextStyle(color: palette.text3, fontSize: 12))),
              Expanded(
                  child: Text(p.$2,
                      style: TextStyle(color: palette.text, fontSize: 12))),
            ],
          ),
        );
      }).toList(),
    );
  }

  String _fmtTime(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final pad = (n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${pad(dt.month)}-${pad(dt.day)} ${pad(dt.hour)}:${pad(dt.minute)}';
  }
}
