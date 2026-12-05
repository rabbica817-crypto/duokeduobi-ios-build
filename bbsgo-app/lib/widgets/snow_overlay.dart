import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 飘雪层（大雪主题）。
///
/// 纯绘制、零图片资源；IgnorePointer 包住，绝不拦截点击。
/// 每帧按时间算出每片雪的位置，不需要维护逐片状态。
class SnowOverlay extends StatefulWidget {
  const SnowOverlay({super.key});

  @override
  State<SnowOverlay> createState() => _SnowOverlayState();
}

class _SnowOverlayState extends State<SnowOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            painter: _SnowPainter(_controller.value),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.progress);

  /// 0..1 的循环进度。
  final double progress;

  static const int _count = 48;

  /// 确定性伪随机：同一个 seed 永远得到同一个 0..1。
  static double _rand(int seed) {
    final x = math.sin(seed * 12.9898) * 43758.5453;
    return x - x.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final paint = Paint();
    for (var i = 0; i < _count; i++) {
      final baseX = _rand(i * 7 + 1) * size.width;
      final speed = 0.35 + _rand(i * 13 + 3) * 0.75;
      final phase = _rand(i * 17 + 5);
      final y = ((progress * speed + phase) % 1.0) * (size.height + 40) - 20;
      final sway =
          math.sin(progress * 2 * math.pi + _rand(i * 23 + 9) * 6.283) *
              (6 + _rand(i * 29 + 2) * 10);
      final x = (baseX + sway) % size.width;
      final radius = 1.2 + _rand(i * 31 + 4) * 2.6;
      paint.color = Colors.white.withValues(
        alpha: 0.55 + _rand(i * 37 + 6) * 0.4,
      );
      canvas.drawCircle(Offset(x, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(_SnowPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
