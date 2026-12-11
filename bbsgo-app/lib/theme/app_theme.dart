import 'package:flutter/material.dart';

/// 品牌色。3.2.0 起换成「液态玻璃」。
///
/// 取色直接来自 design (1).md 的规范表，一个值都没自己发挥：
///   Paper   #F3F2ED  安静、低对比的主页面底色
///   Ink     #202929  标题、正文
///   Scene   #25414A  玻璃需要透过和折射的深色场景
///   Mist    #E4EFEB  轻量蓝绿表面
///   Glint   #FFFFFF  玻璃上缘 1px 高光
///   Focus   #557B79  焦点环
///   Rose    #E94560  主强调（来自瀑布流规范），全站唯一高饱和色
///   Mint    #16C79A  成功、新内容徽标
///
/// 设计原则：
///   1. 玻璃只给悬浮的导航与控制层。正文和信息卡必须实色面——
///      滚动时背景会干扰阅读，这是规范里明确的 Don't。
///   2. 卡片不上浮、不加阴影。任何位移都会打乱瀑布流的列对齐。
///   3. 列间距等于行间距。混用两种间距，错落会变成混乱。
///
/// ⚠️ 改这里**不要**顺手加新图标。Shorebird 补丁不能带资源变更，
/// 新图标会让 MaterialIcons 字体从 7096 字节变大，补丁直接发不出去。
/// 基线可用图标清单见 knowledge-base/20-App注册与多版本补丁.md。
class AppColors {
  const AppColors._();

  /// 焦点环色。浅色模式下所有焦点、次级操作都用它。
  static const Color primary = Color(0xFF557B79);
  /// 深色模式的主色：在 Scene 深底上要够亮才看得清。
  static const Color primaryDark = Color(0xFF7FB3AF);
  static const Color success = Color(0xFF16C79A);
  static const Color danger = Color(0xFFE94560);
  static const Color warn = Color(0xFFB8730A);
  static const Color warnDark = Color(0xFFFFD460);
  static const Color info = Color(0xFF7579E7);
  static const Color infoDark = Color(0xFF9A9DF0);

  /// 玻璃表面。两档：清透（压在照片/场景上）、着色（菜单用）。
  static const Color glassClear = Color(0x1FFFFFFF);   // rgba(255,255,255,.12)
  static const Color glassTinted = Color(0xDBEFF5F2);  // rgba(239,245,242,.86)
  static const Color glassGlint = Color(0xB8FFFFFF);   // 上缘高光
}

/// 主题里额外的一套语义颜色，深浅色模式各一份。
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.text,
    required this.text2,
    required this.text3,
    required this.line,
    required this.primary,
    required this.primarySoft,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color text;
  final Color text2;
  final Color text3;
  final Color line;
  final Color primary;
  final Color primarySoft;

  /// 浅色模式：「Paper 纸面」。
  ///
  /// bg 用规范里的 Paper #F3F2ED，卡片纯白——白卡是为了让图片成为
  /// 唯一的视觉重量，卡片本身不参与竞争。
  /// primary 用 Focus #557B79 而不是 Rose：焦点环和次级操作用灰绿，
  /// Rose 只留给「喜欢 / 收藏 / 选中」这类真正的强调。
  static const AppPalette light = AppPalette(
    bg: Color(0xFFF3F2ED),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFE4EFEB),
    text: Color(0xFF202929),
    text2: Color(0xFF4A5454),
    text3: Color(0xFF8A8A94),
    line: Color(0x14E8E8E8),
    primary: AppColors.primary,
    primarySoft: Color(0xFFE4EFEB),
  );

  /// 深色模式：「Scene 深海」。
  ///
  /// 用规范的 Scene #25414A 一族做底，玻璃浮在上面才有东西可透。
  static const AppPalette dark = AppPalette(
    bg: Color(0xFF16262C),
    surface: Color(0xFF1E353C),
    surface2: Color(0xFF25414A),
    text: Color(0xFFEEF1F7),
    text2: Color(0xFFB6C6C9),
    text3: Color(0xFF7D9498),
    line: Color(0x14FFFFFF),
    primary: AppColors.primaryDark,
    primarySoft: Color(0x267FB3AF),
  );

  /// 橙色主题 · 浅色模式。主色换成活力橙 #E8743B，其余保持纸面低对比基调。
  static const AppPalette orangeLight = AppPalette(
    bg: Color(0xFFF3F2ED),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFFDE8D6),
    text: Color(0xFF202929),
    text2: Color(0xFF4A5454),
    text3: Color(0xFF8A8A94),
    line: Color(0x14E8E8E8),
    primary: Color(0xFFE8743B),
    primarySoft: Color(0xFFFFF0E3),
  );

  /// 橙色主题 · 深色模式。深橙棕底，亮橙做焦点。
  static const AppPalette orangeDark = AppPalette(
    bg: Color(0xFF1A1410),
    surface: Color(0xFF2A1F18),
    surface2: Color(0xFF3D2E22),
    text: Color(0xFFF5EDE6),
    text2: Color(0xFFD4BFB0),
    text3: Color(0xFF9B8472),
    line: Color(0x14FFFFFF),
    primary: Color(0xFFFF9A5C),
    primarySoft: Color(0x33FF9A5C),
  );

  /// 蓝粉渐变 · 浅色模式：冰蓝纸面 + 粉紫主色。
  static const AppPalette bluePinkLight = AppPalette(
    bg: Color(0xFFEEF2FF),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFE8E8FB),
    text: Color(0xFF1A1A2E),
    text2: Color(0xFF4A4A6A),
    text3: Color(0xFF8A8AAA),
    line: Color(0x1A6C63FF),
    primary: Color(0xFFB388FF),
    primarySoft: Color(0xFFF0E6FF),
  );

  /// 蓝粉渐变 · 深色模式：深空蓝底 + 亮粉做焦点。
  static const AppPalette bluePinkDark = AppPalette(
    bg: Color(0xFF0F0A24),
    surface: Color(0xFF1A1540),
    surface2: Color(0xFF261D5C),
    text: Color(0xFFF0EDFF),
    text2: Color(0xFFC8C2E8),
    text3: Color(0xFF8E8AB0),
    line: Color(0x1AFFFFFF),
    primary: Color(0xFFFF7DC9),
    primarySoft: Color(0x33FF7DC9),
  );

  /// 残冬圣诞岛 · 浅色模式：淡紫雪地、暖木残屋、红丝带焦点。
  static const AppPalette xmasRuinLight = AppPalette(
    bg: Color(0xFFE8E2F0),
    surface: Color(0xFFFBF8FF),
    surface2: Color(0xFFD9CFE5),
    text: Color(0xFF2B2033),
    text2: Color(0xFF5A4C66),
    text3: Color(0xFF8C7E99),
    line: Color(0x1A5B4B6E),
    primary: Color(0xFFA8435A),
    primarySoft: Color(0xFFF5DFE5),
  );

  /// 残冬圣诞岛 · 深色模式：暮紫夜空、雪面反光、亮莓红焦点。
  static const AppPalette xmasRuinDark = AppPalette(
    bg: Color(0xFF191320),
    surface: Color(0xFF241A2E),
    surface2: Color(0xFF33243F),
    text: Color(0xFFF4EEF8),
    text2: Color(0xFFCCBFD6),
    text3: Color(0xFF93849F),
    line: Color(0x14FFFFFF),
    primary: Color(0xFFE98B9F),
    primarySoft: Color(0x33E98B9F),
  );

  static AppPalette of(BuildContext context) {
    return Theme.of(context).extension<AppPalette>() ?? AppPalette.light;
  }

  @override
  AppPalette copyWith({
    Color? bg,
    Color? surface,
    Color? surface2,
    Color? text,
    Color? text2,
    Color? text3,
    Color? line,
    Color? primary,
    Color? primarySoft,
  }) {
    return AppPalette(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surface2: surface2 ?? this.surface2,
      text: text ?? this.text,
      text2: text2 ?? this.text2,
      text3: text3 ?? this.text3,
      line: line ?? this.line,
      primary: primary ?? this.primary,
      primarySoft: primarySoft ?? this.primarySoft,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surface2: Color.lerp(surface2, other.surface2, t)!,
      text: Color.lerp(text, other.text, t)!,
      text2: Color.lerp(text2, other.text2, t)!,
      text3: Color.lerp(text3, other.text3, t)!,
      line: Color.lerp(line, other.line, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
    );
  }
}

class AppTheme {
  const AppTheme._();

  static ThemeData light() => _build(Brightness.light, AppPalette.light);

  static ThemeData dark() => _build(Brightness.dark, AppPalette.dark);

  static ThemeData orangeLight() => _build(Brightness.light, AppPalette.orangeLight);

  static ThemeData orangeDark() => _build(Brightness.dark, AppPalette.orangeDark);

  static ThemeData bluePinkLight() => _build(Brightness.light, AppPalette.bluePinkLight);

  static ThemeData bluePinkDark() => _build(Brightness.dark, AppPalette.bluePinkDark);

  static ThemeData xmasRuinLight() => _build(Brightness.light, AppPalette.xmasRuinLight);

  static ThemeData xmasRuinDark() => _build(Brightness.dark, AppPalette.xmasRuinDark);

  /// 节日主题：用节日调色板替换整套主题（按钮、AppBar、导航栏都跟着变）。
  static ThemeData festivalLight(AppPalette palette) => _build(Brightness.light, palette);

  static ThemeData festivalDark(AppPalette palette) => _build(Brightness.dark, palette);

  static ThemeData _build(Brightness brightness, AppPalette palette) {
    final isDark = brightness == Brightness.dark;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: palette.primary,
          brightness: brightness,
        ).copyWith(
          primary: palette.primary,
          onPrimary: Colors.white,
          surface: palette.surface,
          onSurface: palette.text,
          surfaceContainerHighest: palette.surface2,
          outline: palette.text3,
          outlineVariant: palette.line,
          error: AppColors.danger,
        );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.bg,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
    );

    final textTheme = base.textTheme
        .apply(bodyColor: palette.text, displayColor: palette.text)
        .copyWith(
          titleLarge: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: palette.text,
            letterSpacing: 0,
          ),
          titleMedium: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: palette.text,
            letterSpacing: 0,
          ),
          bodyMedium: TextStyle(
            fontSize: 14.5,
            height: 1.55,
            color: palette.text,
          ),
          bodySmall: TextStyle(
            fontSize: 12.5,
            height: 1.45,
            color: palette.text2,
          ),
        );

    return base.copyWith(
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[palette],
      appBarTheme: AppBarTheme(
        backgroundColor: palette.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: palette.text,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: palette.text,
          letterSpacing: 0,
        ),
        iconTheme: IconThemeData(color: palette.text, size: 22),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: palette.primarySoft,
        elevation: 0,
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? palette.primary : palette.text3,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? palette.primary : palette.text3,
          );
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surface2,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 15,
        ),
        hintStyle: TextStyle(color: palette.text3, fontSize: 14.5),
        labelStyle: TextStyle(color: palette.text2, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: palette.primary, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.danger),
        ),
        errorStyle: const TextStyle(fontSize: 12.5),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.text,
          minimumSize: const Size(0, 46),
          side: BorderSide(color: palette.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: palette.primary),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
        contentTextStyle: TextStyle(
          fontSize: 14,
          height: 1.5,
          color: palette.text2,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? palette.surface2 : const Color(0xFF2A2A31),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      dividerTheme: DividerThemeData(
        color: palette.line,
        thickness: 0.8,
        space: 0.8,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: palette.primary,
        linearTrackColor: palette.surface2,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

/// 卡片阴影（Web 端是很轻的投影，这里保持一致）。
List<BoxShadow> softShadow(Brightness brightness) {
  if (brightness == Brightness.dark) return const [];
  return const [
    BoxShadow(color: Color(0x0A141419), blurRadius: 10, offset: Offset(0, 2)),
  ];
}
