import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../models/download.dart';
import '../services/browser_launcher.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/state_views.dart';

/// 下载中心（App 内原生页）。
///
/// 数据来自 /download-api/bootstrap，和网页版下载中心共用一套后端、一套权限：
/// bootstrap 已经按 X-User-Token 过滤掉当前账号看不到的渠道，客户端不再自行判断。
///
/// 点「下载」→ POST /download-api/ticket 换一次性票据（自动带登录态，
/// 内测资格不会丢）→ 用外部浏览器打开 /download-api/go?t=… 让服务端 302
/// 到真实地址。真实链接既不下发到页面，也不在 App 内下载。
class DownloadCenterPage extends StatefulWidget {
  const DownloadCenterPage({super.key});

  @override
  State<DownloadCenterPage> createState() => _DownloadCenterPageState();
}

class _DownloadCenterPageState extends State<DownloadCenterPage> with WidgetsBindingObserver {
  DownloadBootstrap? _data;
  bool _loading = true;
  String? _error;
  String? _downloadingId;
  String _lastUrl = '';
  final Set<String> _expanded = <String>{};
  ScaffoldMessengerState? _messenger;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    reload();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _messenger?.hideCurrentSnackBar();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 跳浏览器下载时 App 会失焦，SnackBar 的 6 秒计时可能被挂起；
    // 回到前台主动收掉，避免黑条一直挂着。
    if (state == AppLifecycleState.resumed) {
      _messenger?.hideCurrentSnackBar();
    }
  }

  Future<void> reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await DownloadApi.bootstrap();
      if (!mounted) return;
      setState(() {
        _data = data;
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
        _error = '下载中心加载失败，请检查网络后重试';
        _loading = false;
      });
    }
  }

  void _toast(String message, {String? actionLabel, VoidCallback? onAction}) {
    if (!mounted) return;
    final messenger = _messenger ?? ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 3),
          action: actionLabel == null || onAction == null
              ? null
              : SnackBarAction(label: actionLabel, onPressed: onAction),
        ),
      );
  }

  Future<void> _copy(String url) async {
    await BrowserLauncher.copy(url);
    _toast('下载链接已复制，粘贴到浏览器即可打开');
  }

  /// 换票据 → 拉起浏览器；am/原生通道都失败时自动复制链接兜底。
  Future<void> _download(DownloadVersion version) async {
    if (_downloadingId != null) return;
    if (!version.hasLink) {
      _toast('这个版本暂时还没上传安装包');
      return;
    }
    setState(() => _downloadingId = version.id);
    try {
      final ticket = await DownloadApi.ticket(version.id);
      final url = DownloadApi.goUrl(ticket);
      _lastUrl = url;
      final opened = await BrowserLauncher.open(url);
      if (!mounted) return;
      if (opened) {
        _toast(
          '已交给浏览器下载，如没反应可复制链接',
          actionLabel: '复制链接',
          onAction: () => _copy(url),
        );
      } else {
        _toast(
          '没能自动打开浏览器，下载链接已复制，粘贴到浏览器即可',
          actionLabel: '再试一次',
          onAction: () => _download(version),
        );
      }
      // 服务端会计一次下载量，稍后刷新让数字跟上（不阻塞交互）
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) reload();
      });
    } on ApiException catch (e) {
      if (mounted) _toast(e.message);
    } catch (_) {
      if (mounted) _toast('下载凭证获取失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  void _toggleExpand(String id) {
    setState(() {
      if (_expanded.contains(id)) {
        _expanded.remove(id);
      } else {
        _expanded.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AppScaffold(
      appBar: AppBar(
        title: const Text('下载中心'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
        actions: [
          IconButton(
            onPressed: reload,
            icon: const Icon(Icons.refresh_rounded, size: 21),
            tooltip: '刷新',
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const LoadingRow(text: '正在获取版本列表')
            : _error != null
                ? ErrorState(message: _error!, onRetry: reload)
                : RefreshIndicator(
                    onRefresh: reload,
                    color: palette.primary,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                      children: [
                        _HeroCard(config: _data!.config),
                        const SizedBox(height: 14),
                        _AccessHint(data: _data!),
                        const SizedBox(height: 20),
                        _SectionHeader(
                          title: '可下载的版本',
                          trailing: '${_data!.versions.length} 个',
                        ),
                        const SizedBox(height: 10),
                        if (_data!.versions.isEmpty)
                          const EmptyState(
                            title: '暂时没有可下载的版本',
                            description: '登录后可能会看到更多内测版本',
                          )
                        else
                          for (final version in _data!.versions)
                            _VersionCard(
                              version: version,
                              expanded: _expanded.contains(version.id),
                              busy: _downloadingId == version.id,
                              onToggle: () => _toggleExpand(version.id),
                              onDownload: () => _download(version),
                              onCopyLast: _lastUrl.isEmpty
                                  ? null
                                  : () => _copy(_lastUrl),
                            ),
                      ],
                    ),
                  ),
      ),
    );
  }
}

/// 顶部渐变主视觉，和首页横幅同一套配色。
class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.config});

  final DownloadConfig config;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.primary, AppColors.primaryDark],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0x33FFFFFF),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  color: Colors.white,
                  size: 23,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      config.title.isEmpty ? '下载中心' : config.title,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      config.subtitle.isEmpty
                          ? '获取最新客户端与内测版本'
                          : config.subtitle,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: Color(0xE6FFFFFF),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (config.notice.trim().isNotEmpty) ...[
            const SizedBox(height: 13),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0x26FFFFFF),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                config.notice.trim(),
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 登录态 / 内测资格提示。locked 是服务端算出「被挡掉几个」。
class _AccessHint extends StatelessWidget {
  const _AccessHint({required this.data});

  final DownloadBootstrap data;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final me = data.me;
    String text;
    if (!me.loggedIn) {
      text = data.lockedCount > 0
          ? '当前为游客，登录后还可查看 ${data.lockedCount} 个内测版本'
          : '当前为游客，登录后可见更多版本';
    } else if (me.beta) {
      text = '内测成员 ${me.nickname.isEmpty ? '' : '· ${me.nickname}'}：已解锁封闭内测版本';
    } else {
      text = data.lockedCount > 0
          ? '已登录，另有 ${data.lockedCount} 个版本仅对受邀内测成员开放'
          : '已登录，当前可见版本已全部展示';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette.surface2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            me.loggedIn
                ? Icons.person_outline_rounded
                : Icons.info_outline_rounded,
            size: 17,
            color: palette.text2,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, height: 1.4, color: palette.text2),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.trailing});

  final String title;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Row(
      children: [
        Container(
          width: 3,
          height: 15,
          decoration: BoxDecoration(
            color: palette.primary,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: palette.text,
          ),
        ),
        const Spacer(),
        Text(
          trailing,
          style: TextStyle(fontSize: 12, color: palette.text3),
        ),
      ],
    );
  }
}

class _VersionCard extends StatelessWidget {
  const _VersionCard({
    required this.version,
    required this.expanded,
    required this.busy,
    required this.onToggle,
    required this.onDownload,
    required this.onCopyLast,
  });

  final DownloadVersion version;
  final bool expanded;
  final bool busy;
  final VoidCallback onToggle;
  final VoidCallback onDownload;
  final VoidCallback? onCopyLast;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final badgeColor = version.isRelease ? AppColors.success : palette.primary;
    final notes = version.notes.trim();
    final hasMore = notes.contains('\n') || notes.length > version.summary.length;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 13),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  version.version,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.text,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withAlpha(28),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  version.channelShort.isEmpty
                      ? version.channelLabel
                      : version.channelShort,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 12,
            runSpacing: 5,
            children: [
              _Meta(text: '${version.platformEmoji} ${version.platformLabel}'),
              if (version.size.isNotEmpty) _Meta(text: version.size),
              if (version.dateLabel.isNotEmpty) _Meta(text: version.dateLabel),
              _Meta(text: '${version.downloads} 次下载'),
            ],
          ),
          const SizedBox(height: 11),
          GestureDetector(
            onTap: hasMore ? onToggle : null,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
              decoration: BoxDecoration(
                color: palette.surface2,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    expanded ? notes : version.summary,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.55,
                      color: palette.text2,
                    ),
                  ),
                  if (hasMore) ...[
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Text(
                          expanded ? '收起更新说明' : '查看完整更新说明',
                          style: TextStyle(fontSize: 11.5, color: palette.primary),
                        ),
                        const SizedBox(width: 2),
                        Transform.rotate(
                          angle: expanded ? 1.5708 : 0,
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 15,
                            color: palette.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 38,
                  child: FilledButton(
                    onPressed: busy ? null : onDownload,
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    child: busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            version.hasLink ? '下载' : '暂无安装包',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
              ),
              if (onCopyLast != null) ...[
                const SizedBox(width: 8),
                SizedBox(
                  height: 38,
                  child: OutlinedButton(
                    onPressed: onCopyLast,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.text2,
                      side: BorderSide(color: palette.line),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    child: const Text('复制链接', style: TextStyle(fontSize: 12.5)),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Text(
      text,
      style: TextStyle(fontSize: 11.5, color: palette.text3),
    );
  }
}
