import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../models/notice.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/state_views.dart';
import 'login_page.dart';
import 'beta_submit_page.dart';

/// 众测通知（处理进度 / 积分到账）。
class BetaNoticesPage extends StatefulWidget {
  const BetaNoticesPage({super.key});

  @override
  State<BetaNoticesPage> createState() => _BetaNoticesPageState();
}

class _BetaNoticesPageState extends State<BetaNoticesPage> {
  List<BetaNotice> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Session.instance.isLoggedIn) {
      setState(() {
        _loading = false;
        _items = const [];
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final feed = await BetaApi.notices();
      if (!mounted) return;
      setState(() {
        _items = feed.items;
        _loading = false;
      });
      // 打开即视为已读（全部）
      if (feed.unread > 0) {
        BetaApi.noticesRead();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '通知加载失败';
        _loading = false;
      });
    }
  }

  Future<void> _openLogin() async {
    final ok = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (context) => const LoginPage()));
    if (ok == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AppScaffold(
      appBar: AppBar(
        title: const Text('我的通知'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
      ),
      body: SafeArea(
        top: false,
        child: !Session.instance.isLoggedIn
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.notifications_none_rounded,
                        size: 44,
                        color: palette.text3,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '登录后查看通知',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: palette.text,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _openLogin,
                        child: const Text('去登录'),
                      ),
                    ],
                  ),
                ),
              )
            : _loading
                ? const LoadingRow(text: '正在加载通知')
                : _error != null
                    ? ErrorState(message: _error!, onRetry: _load)
                    : _items.isEmpty
                        ? const EmptyState(
                            icon: Icons.notifications_none_rounded,
                            title: '暂无通知',
                            description: '反馈被处理、积分到账时会在这里提醒你',
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            color: palette.primary,
                            child: ListView.separated(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                              itemCount: _items.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final n = _items[index];
                                // 回访提醒：点一下直接去提交新反馈，并预选关联原反馈
                                final isRevisit =
                                    n.itemId.isNotEmpty && n.title.contains('回访');
                                return _NoticeCard(
                                  notice: n,
                                  onTap: isRevisit
                                      ? () async {
                                          await Navigator.of(context).push<void>(
                                            MaterialPageRoute(
                                              builder: (_) => BetaSubmitPage(
                                                revisitOf: n.itemId,
                                              ),
                                            ),
                                          );
                                          if (mounted) _load();
                                        }
                                      : null,
                                );
                              },
                            ),
                          ),
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.notice, this.onTap});

  final BetaNotice notice;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!notice.read)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 5, right: 8),
                  decoration: BoxDecoration(
                    color: palette.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              Expanded(
                child: Text(
                  notice.title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: notice.read ? FontWeight.w500 : FontWeight.w700,
                    color: palette.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            notice.content,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: palette.text2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            timeAgo(notice.time),
            style: TextStyle(fontSize: 11.5, color: palette.text3),
          ),
        ],
      ),
      ),
    );
  }
}
