import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../models/shop.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/state_views.dart';
import 'login_page.dart';

class ShopPage extends StatefulWidget {
  const ShopPage({super.key});

  @override
  State<ShopPage> createState() => ShopPageState();
}

class ShopPageState extends State<ShopPage> {
  ShopBootstrap? _boot;
  ShopSelf? _me;
  bool _loading = true;
  String? _error;
  int _shopNo = 1;

  /// false = 测试服商城（测试积分）；true = 正式服商城（正式积分）。
  /// 只在测试包里出现这个切换。
  bool _formal = false;

  /// 请求序号：切换测试 / 正式服后，旧环境的响应不能再覆盖新数据。
  int _reloadSeq = 0;

  @override
  void initState() {
    super.initState();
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
    final formal = _formal;
    final seq = ++_reloadSeq;
    if (_boot == null && mounted) {
      setState(() => _loading = true);
    }
    try {
      final boot = await ShopApi.bootstrap(formal: formal);
      if (!mounted || seq != _reloadSeq || formal != _formal) return;
      ShopSelf? me;
      if (boot.me != null) {
        try {
          me = await ShopApi.me(formal: formal);
        } catch (_) {
          me = null;
        }
        if (!mounted || seq != _reloadSeq || formal != _formal) return;
      }
      setState(() {
        _boot = boot;
        _me = me;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!mounted || seq != _reloadSeq || formal != _formal) return;
      if (_boot == null) setState(() => _error = error.message);
    } catch (_) {
      if (!mounted || seq != _reloadSeq || formal != _formal) return;
      if (_boot == null) setState(() => _error = '商城加载失败，请稍后重试');
    } finally {
      if (mounted && seq == _reloadSeq && formal == _formal) {
        setState(() => _loading = false);
      }
    }
  }

  /// 测试包专用：在「测试服商城」和「正式服商城」之间切换。
  Future<void> _switchArea(bool formal) async {
    if (_formal == formal) return;
    setState(() {
      _formal = formal;
      _boot = null;
      _me = null;
      _shopNo = 1;
      _loading = true;
      _error = null;
    });
    await reload();
  }

  void _toast(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    // 连续点多个不可兑换道具时，hideCurrentSnackBar 只会把当前那条淡出，
    // 后面的仍排在队列里 → 提示延迟、内容和最后点击的道具对不上。
    // clearSnackBars 把当前和队列一起清掉，保证最新提示立即出现。
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openLogin() async {
    final result = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (context) => const LoginPage()));
    if (result == true) {
      _toast('登录成功');
      await reload();
    }
  }

  ShopAccess? _access(int no) {
    final shops = _boot?.shops ?? const <ShopAccess>[];
    for (final shop in shops) {
      if (shop.no == no) return shop;
    }
    return null;
  }

  Future<void> _openRedeem(ShopProduct product) async {
    if (!Session.instance.isLoggedIn) {
      _toast('登录后才能兑换');
      await _openLogin();
      return;
    }
    if (_me == null) {
      _toast('积分信息还没加载好，请下拉刷新后重试');
      await reload();
      return;
    }
    final points = _me?.points ?? 0;
    if (points < product.price) {
      _toast('积分不足，还差 ${product.price - points} 分');
      return;
    }

    final message = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return _RedeemSheet(
          product: product,
          points: points,
          initialGameId: _me?.gameId ?? '',
          onSubmit: (gameId) async {
            final result = await ShopApi.redeem(
              productId: product.id,
              gameId: product.needGameId ? gameId : null,
              formal: _formal,
            );
            if (product.isMakeupCard) {
              return '补签卡 +1，现有 ${result.makeupCards ?? '?'} 张';
            }
            if (product.needGameId) {
              return '兑换成功，已进入待发货，剩余 ${result.points} 积分';
            }
            return '兑换成功，剩余 ${result.points} 积分';
          },
        );
      },
    );

    if (message != null && mounted) {
      _toast(message);
      await reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return AppScaffold(
      body: SafeArea(
        bottom: false,
        child: _loading && _boot == null
            ? const Center(child: CircularProgressIndicator())
            : _boot == null
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: EdgeInsets.only(
                  top: 40,
                  bottom: bottomSafeInset(context) + 24,
                ),
                children: [
                  ErrorState(message: _error ?? '商城加载失败', onRetry: reload),
                ],
              )
            : RefreshIndicator(
                onRefresh: reload,
                child: _buildContent(context, palette),
              ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, AppPalette palette) {
    final boot = _boot!;
    final me = _me;
    final loggedIn = Session.instance.isLoggedIn;
    final points = me?.points;

    final shopName = _access(_shopNo)?.name ?? '商城';
    final products = boot.products
        .where((product) => product.shopNo == _shopNo)
        .toList();
    final access = _access(_shopNo);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomSafeInset(context) + 28),
      children: [
        Row(
          children: [
            Text(
              '积分商城',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: palette.text,
              ),
            ),
            const Spacer(),
            IconButton(
              onPressed: reload,
              icon: const Icon(Icons.refresh_rounded, size: 21),
              color: palette.text2,
              tooltip: '刷新',
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (ApiConfig.testMode) ...[
          Row(
            children: [
              Expanded(
                child: _ShopTab(
                  label: '测试服商城',
                  emoji: '🧪',
                  active: !_formal,
                  onTap: () => _switchArea(false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ShopTab(
                  label: '正式服商城',
                  emoji: '🏛️',
                  active: _formal,
                  onTap: () => _switchArea(true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        _ShopHero(
          points: loggedIn ? points : null,
          me: loggedIn ? me : null,
          loggedIn: loggedIn,
          onLogin: _openLogin,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: boot.shops.map((shop) {
            return SizedBox(
              width: double.infinity,
              child: _ShopTab(
                label: shop.name,
                emoji: shop.emoji,
                active: _shopNo == shop.no,
                locked: !shop.unlocked,
                onTap: () => setState(() => _shopNo = shop.no),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 18),
        _SectionTitle(text: '$shopName · ${products.length} 件'),
        const SizedBox(height: 10),
        if (access != null && !access.unlocked)
          EmptyState(
            icon: Icons.lock_outline_rounded,
            title: '$shopName尚未解锁',
            description: access.hint.isNotEmpty
                ? access.hint
                : (access.threshold != null
                      ? '余额满 ${access.threshold} 分，或达到 ${access.levelNeed} 级'
                      : '达到 ${access.levelNeed} 级解锁'),
          )
        else if (products.isEmpty)
          const EmptyState(
            icon: Icons.inventory_2_outlined,
            title: '这个商城还没上架商品',
            description: '等站长上新，或者去别的商城看看',
          )
        else
          for (final product in products) ...[
            _ProductCard(
              product: product,
              onRedeem: () => _openRedeem(product),
            ),
            const SizedBox(height: 12),
          ],
        if (loggedIn && me != null) ...[
          const SizedBox(height: 10),
          _SectionTitle(text: '我的兑换'),
          const SizedBox(height: 10),
          if (me.orders.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 20),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                '还没有兑换记录',
                style: TextStyle(fontSize: 12.5, color: palette.text3),
              ),
            )
          else
            for (final order in me.orders) ...[
              _OrderTile(order: order),
              const SizedBox(height: 8),
            ],
        ],
        if (!loggedIn) ...[
          const SizedBox(height: 14),
          Center(
            child: Text(
              '登录后可查看积分余额与兑换记录',
              style: TextStyle(fontSize: 12, color: palette.text3),
            ),
          ),
        ],
      ],
    );
  }
}

class _ShopHero extends StatelessWidget {
  const _ShopHero({
    required this.points,
    required this.me,
    required this.loggedIn,
    required this.onLogin,
  });

  final int? points;
  final ShopSelf? me;
  final bool loggedIn;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.primary,
            Color.lerp(palette.primary, Colors.black, 0.16)!,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: palette.primary.withValues(alpha: 0.22),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '我的积分',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.white.withValues(alpha: 0.82),
                ),
              ),
              const Spacer(),
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.shopping_bag_outlined,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          // 未登录时不摆数字位：空着比摆个「— 分」更像话
          if (loggedIn)
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  points == null ? '—' : '$points',
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.2,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  '分',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
              ],
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '登录后查看积分余额',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(alpha: 0.94),
                  height: 1.5,
                ),
              ),
            ),
          if (me != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _HeroTag(text: '本月已获 ${me!.monthEarned}'),
                _HeroTag(text: '效率 ${me!.rateLabel}'),
                _HeroTag(
                  text:
                      '补签卡 ${me!.makeupCards} · 本月用 ${me!.makeupUsed}/${me!.makeupLimit}',
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Text(
            '游戏内道具兑换后需绑定游戏 ID，由站长统一发货；等级与经验在「我的」页面查看',
            style: TextStyle(
              fontSize: 11,
              height: 1.55,
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
          if (!loggedIn) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onLogin,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: palette.primary,
                  minimumSize: const Size(0, 44),
                ),
                child: const Text('登录 / 注册'),
              ),
            ),
          ] else if (points == null) ...[
            const SizedBox(height: 10),
            Text(
              '积分信息加载中，下拉可刷新',
              style: TextStyle(
                fontSize: 11,
                color: Colors.white.withValues(alpha: 0.72),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HeroTag extends StatelessWidget {
  const _HeroTag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, color: Colors.white),
      ),
    );
  }
}

class _ShopTab extends StatelessWidget {
  const _ShopTab({
    required this.label,
    required this.emoji,
    required this.active,
    required this.onTap,
    this.locked = false,
  });

  final String label;
  final String emoji;
  final bool active;
  final VoidCallback onTap;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: active ? palette.surface : palette.surface2,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active ? palette.line : Colors.transparent,
            ),
            boxShadow: active ? softShadow(Theme.of(context).brightness) : null,
          ),
          child: Row(
            children: [
              Text(locked ? '🔒' : emoji, style: const TextStyle(fontSize: 16)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? palette.primary : palette.text2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: palette.text,
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product, required this.onRedeem});

  final ShopProduct product;
  final VoidCallback onRedeem;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final disabled = product.soldOut;
    final limitNote = product.note.isNotEmpty
        ? product.note
        : (product.monthlyLimit > 0
              ? '每月限购 ${product.monthlyLimit} ${product.unit.isEmpty ? '个' : product.unit}'
              : '');
    final monthlyLeftNote = product.hasMonthlyLimit && product.monthlyLeft >= 0
        ? (product.monthlyLeft == 0
              ? '本月已兑完'
              : '本月还可兑换 ${product.monthlyLeft} 次')
        : '';

    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: disabled ? null : onRedeem,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: SizedBox(
                  width: 54,
                  height: 54,
                  child: product.image.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: ApiConfig.media(product.image),
                          fit: BoxFit.cover,
                          errorWidget: (context, url, error) =>
                              _ProductThumb(icon: product.icon),
                        )
                      : _ProductThumb(icon: product.icon),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            product.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              height: 1.35,
                              fontWeight: FontWeight.w600,
                              color: palette.text,
                            ),
                          ),
                        ),
                        if (product.isMakeupCard) ...[
                          const SizedBox(width: 6),
                          _Flag(text: '补签卡', color: palette.primary),
                        ],
                      ],
                    ),
                    if (product.desc.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        product.desc,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: palette.text2,
                        ),
                      ),
                    ],
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Text(
                          '${product.price}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: palette.primary,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '积分',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: palette.text3,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            product.stockText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: palette.text3,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (limitNote.isNotEmpty ||
                        monthlyLeftNote.isNotEmpty ||
                        product.needGameId) ...[
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (limitNote.isNotEmpty)
                            _Flag(text: limitNote, color: palette.text2),
                          if (monthlyLeftNote.isNotEmpty)
                            _Flag(
                              text: monthlyLeftNote,
                              color: product.monthlyLeft == 0
                                  ? palette.text3
                                  : palette.primary,
                            ),
                          if (product.needGameId)
                            _Flag(text: '需游戏 ID', color: palette.primary),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 22),
                child: FilledButton(
                  onPressed: disabled ? null : onRedeem,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                    disabledBackgroundColor: palette.surface2,
                    disabledForegroundColor: palette.text3,
                  ),
                  child: Text(product.soldOut ? '已兑完' : '兑换'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductThumb extends StatelessWidget {
  const _ProductThumb({required this.icon});

  final String icon;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      color: palette.surface2,
      alignment: Alignment.center,
      child: Text(
        icon.isEmpty ? '🎁' : icon,
        style: const TextStyle(fontSize: 26),
      ),
    );
  }
}

class _Flag extends StatelessWidget {
  const _Flag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color == palette.primary
            ? palette.primarySoft
            : palette.surface2,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 10, height: 1.4, color: color),
      ),
    );
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({required this.order});

  final ShopOrder order;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    final pending = order.deliverStatus == 'pending';
    final delivered = order.deliverStatus == 'done';
    final badgeText = pending
        ? '待发货'
        : delivered
        ? '已发货'
        : order.statusText;
    final badgeColor = pending
        ? palette.primary
        : delivered
        ? AppColors.success
        : palette.text3;

    final detailParts = <String>[
      timeAgo(order.createTime),
      '花费 ${order.price} 分',
      if (order.shopNo > 0) '${order.shopNo} 号商城',
      if (delivered && order.gameId.isNotEmpty) '发货至 ${order.gameId}',
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: palette.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detailParts.join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: palette.text3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              badgeText,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: badgeColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RedeemSheet extends StatefulWidget {
  const _RedeemSheet({
    required this.product,
    required this.points,
    required this.initialGameId,
    required this.onSubmit,
  });

  final ShopProduct product;
  final int points;
  final String initialGameId;
  final Future<String> Function(String gameId) onSubmit;

  @override
  State<_RedeemSheet> createState() => _RedeemSheetState();
}

class _RedeemSheetState extends State<_RedeemSheet> {
  late final TextEditingController _gameId = TextEditingController(
    text: widget.initialGameId,
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _gameId.dispose();
    super.dispose();
  }

  bool get _needGameId => widget.product.needGameId;

  bool get _canSubmit {
    if (_busy) return false;
    if (_needGameId && _gameId.text.trim().isEmpty) return false;
    return true;
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await widget.onSubmit(_gameId.text.trim());
      if (!mounted) return;
      Navigator.of(context).pop(message);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '兑换失败，请稍后重试';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final product = widget.product;
    final remaining = widget.points - product.price;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.line,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: palette.surface2,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        product.icon.isEmpty ? '🎁' : product.icon,
                        style: const TextStyle(fontSize: 25),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            product.title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: palette.text,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${product.price} 积分'
                            '${product.monthlyLimit > 0 ? ' · 每月限购 ${product.monthlyLimit} ${product.unit.isEmpty ? '个' : product.unit}' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.text2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _busy
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                      color: palette.text3,
                      tooltip: '关闭',
                    ),
                  ],
                ),
                if (product.desc.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    product.desc,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.55,
                      color: palette.text2,
                    ),
                  ),
                ],
                if (product.hasMonthlyLimit && product.monthlyLeft >= 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    product.monthlyLeft == 0
                        ? '本月已兑完'
                        : '本月还可兑换 ${product.monthlyLeft} 次',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: product.monthlyLeft == 0
                          ? palette.text3
                          : palette.primary,
                    ),
                  ),
                ],
                if (_needGameId) ...[
                  const SizedBox(height: 16),
                  Text(
                    '游戏内 ID',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: palette.text2,
                    ),
                  ),
                  const SizedBox(height: 7),
                  TextField(
                    controller: _gameId,
                    maxLength: 40,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 14.5, color: palette.text),
                    decoration: const InputDecoration(
                      hintText: '填写游戏内角色 ID',
                      counterText: '',
                      prefixIcon: Icon(Icons.sports_esports_outlined, size: 20),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '站长按这个 ID 发货；绑定一次以后自动带出，可在「我的 → 游戏账号」修改',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.45,
                      color: palette.text3,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surface2,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '兑换后扣除 ${product.price} 积分，剩余 ${remaining < 0 ? 0 : remaining} 分'
                    '${_needGameId ? '，订单会进入待发货。' : '。'}',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: palette.text2,
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.danger,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => Navigator.of(context).pop(),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _canSubmit ? _submit : null,
                        child: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('确认兑换'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
