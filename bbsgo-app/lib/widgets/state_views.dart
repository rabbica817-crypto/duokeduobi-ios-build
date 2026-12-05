import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.description,
    this.icon = Icons.inventory_2_outlined,
    this.action,
  });

  final String title;
  final String? description;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: palette.surface2,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(icon, color: palette.text3, size: 30),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
              color: palette.text,
            ),
          ),
          if (description != null && description!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              description!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.5, color: palette.text3),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    );
  }
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.cloud_off_outlined,
      title: '加载失败',
      description: message,
      action: onRetry == null
          ? null
          : FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重试'),
            ),
    );
  }
}

class LoadingRow extends StatelessWidget {
  const LoadingRow({super.key, this.text = '加载中'});

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: palette.primary,
            ),
          ),
          const SizedBox(width: 10),
          Text(text, style: TextStyle(fontSize: 13, color: palette.text3)),
        ],
      ),
    );
  }
}

/// 首页信息流骨架屏：呼吸式灰块，避免首屏白屏跳动。
class SkeletonFeed extends StatefulWidget {
  const SkeletonFeed({super.key, this.count = 4});

  final int count;

  @override
  State<SkeletonFeed> createState() => _SkeletonFeedState();
}

class _SkeletonFeedState extends State<SkeletonFeed>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final block = palette.surface2;

    Widget bar({required double width, double height = 12, double radius = 6}) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: block,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
    }

    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.5,
        end: 1,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
      child: ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        itemCount: widget.count,
        itemBuilder: (context, index) {
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    bar(width: 26, height: 26, radius: 13),
                    const SizedBox(width: 8),
                    bar(width: 90),
                    const SizedBox(width: 10),
                    bar(width: 46),
                  ],
                ),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (context, constraints) => bar(
                    width: constraints.maxWidth * 0.82,
                    height: 17,
                    radius: 7,
                  ),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) =>
                      bar(width: constraints.maxWidth * 0.64, height: 13),
                ),
                const SizedBox(height: 8),
                bar(width: 150, height: 12),
                const SizedBox(height: 16),
                Row(
                  children: [
                    bar(width: 42, height: 12),
                    const SizedBox(width: 16),
                    bar(width: 42, height: 12),
                    const SizedBox(width: 16),
                    bar(width: 42, height: 12),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
