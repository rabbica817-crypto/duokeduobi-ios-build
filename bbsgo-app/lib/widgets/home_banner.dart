import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../api/config.dart';
import '../api/endpoints.dart';
import '../models/activity.dart';
import '../pages/activity_hall_page.dart';
import '../pages/survey_page.dart';
import '../pages/topic_detail_page.dart';
import '../services/browser_launcher.dart';
import '../theme/app_theme.dart';

/// 首页横幅（网络托管）。
///
/// 图片由活动服务托管在 /activity-api/file/ 下，管理员在后台增删改，
/// 客户端不做任何内置素材。行为：
///   - 0 条：整块不占位（不是留白）
///   - 1 条：静态显示
///   - 多条：每 3 秒自动轮播，可手动滑动
///   - 图片加载失败：纯色底 + 标题文字降级，不显示破图
class HomeBannerCarousel extends StatefulWidget {
  const HomeBannerCarousel({super.key});

  @override
  State<HomeBannerCarousel> createState() => _HomeBannerCarouselState();
}

class _HomeBannerCarouselState extends State<HomeBannerCarousel> {
  List<HomeBanner> _banners = const [];
  bool _loading = true;

  final PageController _controller = PageController();
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await ShopApi.homeBanners();
      if (!mounted) return;
      setState(() {
        _banners = list;
        _loading = false;
      });
      _restartTimer();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _banners = const [];
        _loading = false;
      });
    }
  }

  void _restartTimer() {
    _timer?.cancel();
    if (_banners.length < 2) return;
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || !_controller.hasClients) return;
      final next = (_index + 1) % _banners.length;
      _controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// 正在跳转时加锁，避免连点重复压栈。
  bool _navigating = false;

  Future<void> _onTap(HomeBanner banner) async {
    if (_navigating) return;
    switch (banner.targetType) {
      case 'survey':
        await _openSurvey(banner.targetId);
        return;
      case 'activity':
        await _push(const ActivityHallPage());
        return;
      case 'topic':
        if (banner.targetId.isEmpty) return;
        await _push(TopicDetailPage(topicId: banner.targetId));
        return;
      case 'url':
        await _openUrl(banner);
        return;
      default:
        // 空 target 或未知类型：静默返回，不打扰用户。
        return;
    }
  }

  /// 拉 bootstrap 找到对应问卷活动，再带「已提交」状态进问卷页。
  Future<void> _openSurvey(String activityId) async {
    if (activityId.isEmpty) return;
    _navigating = true;
    ActivityBootstrap boot;
    try {
      boot = await ShopApi.activityBootstrap();
    } catch (_) {
      _navigating = false;
      if (mounted) _toast('活动加载失败，请稍后重试');
      return;
    }
    _navigating = false;
    if (!mounted) return;

    ActivityInfo? found;
    for (final activity in boot.activities) {
      if (activity.id == activityId) {
        found = activity;
        break;
      }
    }
    // 活动已被删除 / 不在当前用户可见范围：静默返回。
    if (found == null) return;
    final activity = found;
    await _push(
      SurveyPage(
        activity: activity,
        alreadySubmitted: boot.submittedSurveys.contains(activity.id),
      ),
    );
  }

  Future<void> _openUrl(HomeBanner banner) async {
    final raw = (banner.targetUrl.isNotEmpty ? banner.targetUrl : banner.linkUrl).trim();
    if (raw.isEmpty) return;
    final url = raw.startsWith('http://') || raw.startsWith('https://')
        ? raw
        : '${ApiConfig.serviceBase}${raw.startsWith('/') ? raw : '/$raw'}';
    _navigating = true;
    try {
      // 返回 false 表示没能拉起浏览器（只复制到了剪贴板），提示用户手动粘贴。
      final opened = await BrowserLauncher.open(url);
      if (!opened && mounted) _toast('链接已复制到剪贴板');
    } finally {
      _navigating = false;
    }
  }

  Future<void> _push(Widget page) async {
    _navigating = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (context) => page),
      );
    } finally {
      if (mounted) _navigating = false;
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const _BannerSkeleton();
    }
    if (_banners.isEmpty) return const SizedBox.shrink();

    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 16 / 6.6,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: PageView.builder(
                controller: _controller,
                itemCount: _banners.length,
                onPageChanged: (value) => setState(() => _index = value),
                itemBuilder: (context, i) {
                  final banner = _banners[i];
                  return GestureDetector(
                    onTap: () => _onTap(banner),
                    child: _BannerImage(banner: banner, palette: palette),
                  );
                },
              ),
            ),
          ),
          if (_banners.length > 1) ...[
            const SizedBox(height: 7),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _banners.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _index ? 16 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _index ? palette.primary : palette.line,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _BannerImage extends StatelessWidget {
  const _BannerImage({required this.banner, required this.palette});

  final HomeBanner banner;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final url = ApiConfig.serviceMedia(banner.image);
    if (url.isEmpty) return _fallback(palette);
    return CachedNetworkImage(
      imageUrl: url,
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.cover,
      placeholder: (context, value) => Container(
        color: palette.surface2,
      ),
      errorWidget: (context, url, error) => _fallback(palette),
    );
  }

  /// 失败降级：主色纯底 + 标题，保证还能看出这是什么活动。
  Widget _fallback(AppPalette palette) {
    return Container(
      color: palette.primary,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(
        banner.title.isEmpty ? '薪火计划' : banner.title,
        maxLines: 2,
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _BannerSkeleton extends StatelessWidget {
  const _BannerSkeleton();

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: AspectRatio(
        aspectRatio: 16 / 6.6,
        child: Container(
          decoration: BoxDecoration(
            color: palette.surface2,
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    );
  }
}
