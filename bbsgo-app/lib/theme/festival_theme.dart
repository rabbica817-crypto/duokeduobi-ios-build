import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 节日主题（内置包体，不联网）。
///
/// 规则（审查员口径）：
///   - 全部**不可关闭**，到日子自动生效，覆盖用户自选主题；
///   - 按**设备本地日期**判断，启动和切回前台时各匹配一次；
///   - 过完当天自动恢复用户原来的主题；
///   - 公祭日整站灰度，连图片一起压灰；大雪加飘雪；其余只换配色。
///
/// 时间窗只认节日当天（圣诞是 24、25 两天），避免「提前一周就变圣诞」。
enum FestivalKind { daxue, gongji, dongzhi, shengdan }

class FestivalTheme {
  const FestivalTheme({
    required this.kind,
    required this.label,
    required this.light,
    required this.dark,
    this.grayscale = false,
    this.snow = false,
  });

  final FestivalKind kind;
  final String label;
  final AppPalette light;
  final AppPalette dark;

  /// 全站灰度（公祭日），用 ColorFiltered 包住整棵树，图片也一起灰。
  final bool grayscale;

  /// 飘雪层（大雪）。
  final bool snow;

  AppPalette paletteFor(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}

/// 大雪 · 12/7：冷白蓝 + 飘雪。
const _daxue = FestivalTheme(
  kind: FestivalKind.daxue,
  label: '大雪',
  snow: true,
  light: AppPalette(
    bg: Color(0xFFEAF1F7),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFDCE9F4),
    text: Color(0xFF1E2A33),
    text2: Color(0xFF4B5C68),
    text3: Color(0xFF8697A3),
    line: Color(0x14207C9E),
    primary: Color(0xFF5A8FBF),
    primarySoft: Color(0xFFE1EDF7),
  ),
  dark: AppPalette(
    bg: Color(0xFF0F1B26),
    surface: Color(0xFF17293A),
    surface2: Color(0xFF1F3548),
    text: Color(0xFFE8F1F8),
    text2: Color(0xFFB4C7D6),
    text3: Color(0xFF7D95A6),
    line: Color(0x14FFFFFF),
    primary: Color(0xFF8FBEE4),
    primarySoft: Color(0x338FBEE4),
  ),
);

/// 国家公祭日 · 12/13：全站灰度，配色本身也去饱和。
const _gongji = FestivalTheme(
  kind: FestivalKind.gongji,
  label: '国家公祭日',
  grayscale: true,
  light: AppPalette(
    bg: Color(0xFFF2F2F2),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFE6E6E6),
    text: Color(0xFF1A1A1A),
    text2: Color(0xFF4D4D4D),
    text3: Color(0xFF8C8C8C),
    line: Color(0x14000000),
    primary: Color(0xFF555555),
    primarySoft: Color(0xFFE8E8E8),
  ),
  dark: AppPalette(
    bg: Color(0xFF141414),
    surface: Color(0xFF1F1F1F),
    surface2: Color(0xFF2A2A2A),
    text: Color(0xFFF0F0F0),
    text2: Color(0xFFC4C4C4),
    text3: Color(0xFF8E8E8E),
    line: Color(0x14FFFFFF),
    primary: Color(0xFFC4C4C4),
    primarySoft: Color(0x33FFFFFF),
  ),
);

/// 冬至 · 12/22：暖米黄。
const _dongzhi = FestivalTheme(
  kind: FestivalKind.dongzhi,
  label: '冬至',
  light: AppPalette(
    bg: Color(0xFFF7F1E6),
    surface: Color(0xFFFFFDF8),
    surface2: Color(0xFFF0E4D2),
    text: Color(0xFF3A2E22),
    text2: Color(0xFF6B5947),
    text3: Color(0xFFA08D79),
    line: Color(0x14000000),
    primary: Color(0xFFC9855A),
    primarySoft: Color(0xFFF6E6D6),
  ),
  dark: AppPalette(
    bg: Color(0xFF1F1710),
    surface: Color(0xFF2C2218),
    surface2: Color(0xFF3A2D20),
    text: Color(0xFFF5EBDD),
    text2: Color(0xFFD4C2AC),
    text3: Color(0xFF9E8B74),
    line: Color(0x14FFFFFF),
    primary: Color(0xFFE0A26E),
    primarySoft: Color(0x33E0A26E),
  ),
);

/// 圣诞 · 12/24-25：红绿金。
const _shengdan = FestivalTheme(
  kind: FestivalKind.shengdan,
  label: '圣诞节',
  light: AppPalette(
    bg: Color(0xFFF5F7F4),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFE7F0E6),
    text: Color(0xFF1E2A26),
    text2: Color(0xFF44564E),
    text3: Color(0xFF7E9088),
    line: Color(0x14000000),
    primary: Color(0xFFC0392B),
    primarySoft: Color(0xFFF7E4DC),
  ),
  dark: AppPalette(
    bg: Color(0xFF141A16),
    surface: Color(0xFF1D2620),
    surface2: Color(0xFF26332A),
    text: Color(0xFFEAF2EC),
    text2: Color(0xFFB8C9BE),
    text3: Color(0xFF7F948A),
    line: Color(0x14FFFFFF),
    primary: Color(0xFFE05A4B),
    primarySoft: Color(0x33E05A4B),
  ),
);

/// 四个节日的固定顺序（后台调试列表也按这个来）。
const List<FestivalTheme> kFestivalThemes = [
  _daxue,
  _gongji,
  _dongzhi,
  _shengdan,
];

/// 按设备本地日期匹配今天该用哪套节日主题；没有则返回 null（用用户主题）。
FestivalTheme? resolveFestival(DateTime now) {
  if (now.month != 12) return null;
  switch (now.day) {
    case 7:
      return _daxue;
    case 13:
      return _gongji;
    case 22:
      return _dongzhi;
    case 24:
    case 25:
      return _shengdan;
    default:
      return null;
  }
}
