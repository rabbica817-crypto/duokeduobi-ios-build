import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/config.dart';
import '../api/endpoints.dart';
import '../config/app_version.dart';
import '../models/beta.dart';
import '../state/session.dart';

/// 全局暗水印控制器。
///
/// 从 `/beta-api/config` 拉开关与参数。默认关闭；开启后会在整屏平铺当前
/// 用户昵称（极低对比度），管理员截图后可在后台用「暗水印解密」工具还原。
class WatermarkController extends ChangeNotifier {
  WatermarkController._();

  static final WatermarkController instance = WatermarkController._();

  BetaWatermarkConfig config = BetaWatermarkConfig.off;

  Future<void> load() async {
    try {
      final next = await BetaApi.watermarkConfig();
      config = next;
      notifyListeners();
    } catch (_) {
      // 拉不到就保持关闭，不影响正常使用
    }
  }
}

/// 屏幕最上层的暗水印层。不拦截任何手势。
class WatermarkOverlay extends StatelessWidget {
  const WatermarkOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([WatermarkController.instance, Session.instance]),
      builder: (context, _) {
        final user = Session.instance.user;
        final cfg = WatermarkController.instance.config;
        // 测试包固定使用这组参数（透明度 0.08 / 倾斜 -22° / 间距 120），
        // 不受后台开关和最低版本限制，保证测试服截图一定带水印。
        final forced = ApiConfig.testMode;
        final enabled = user != null &&
            (forced || (cfg.enabled && kAppBuild >= cfg.minVersionCode));
        if (!enabled) return const SizedBox.shrink();

        final label = user.nickname.isNotEmpty ? user.nickname : user.username;
        final text = '$label · ${user.id}';
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return IgnorePointer(
          child: SizedBox.expand(
            child: CustomPaint(
              painter: _WatermarkPainter(
                text: text,
                isDark: isDark,
                opacity: forced ? 0.08 : cfg.opacity,
                rotateDeg: forced ? -22 : cfg.rotate,
                gap: forced ? 120 : cfg.gap.toDouble(),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WatermarkPainter extends CustomPainter {
  _WatermarkPainter({
    required this.text,
    required this.isDark,
    required this.opacity,
    required this.rotateDeg,
    required this.gap,
  });

  final String text;
  final bool isDark;
  final double opacity;
  final double rotateDeg;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final color = (isDark ? Colors.white : Colors.black).withValues(
      alpha: opacity.clamp(0.01, 0.5),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.5,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final stepX = math.max(tp.width + gap, 120.0);
    final stepY = math.max(tp.height + gap * 0.6, 90.0);
    final diag = math.sqrt(size.width * size.width + size.height * size.height);

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(rotateDeg * math.pi / 180);
    for (double y = -diag; y <= diag; y += stepY) {
      for (double x = -diag; x <= diag; x += stepX) {
        tp.paint(canvas, Offset(x, y));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WatermarkPainter old) =>
      old.text != text ||
      old.isDark != isDark ||
      old.opacity != opacity ||
      old.rotateDeg != rotateDeg ||
      old.gap != gap;
}
