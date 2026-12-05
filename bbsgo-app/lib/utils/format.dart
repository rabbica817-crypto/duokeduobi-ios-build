/// 时间 / 数字格式化，与 Web 端 src/lib/format.ts 的行为保持一致。
library;

int toMillis(int? ts) {
  if (ts == null || ts <= 0) return 0;
  return ts < 1000000000000 ? ts * 1000 : ts;
}

String timeAgo(int? ts) {
  final ms = toMillis(ts);
  if (ms == 0) return '';
  final diff = DateTime.now().millisecondsSinceEpoch - ms;
  if (diff < 0) return '刚刚';
  final minutes = diff ~/ 60000;
  if (minutes < 1) return '刚刚';
  if (minutes < 60) return '$minutes 分钟前';
  final hours = minutes ~/ 60;
  if (hours < 24) return '$hours 小时前';
  final days = hours ~/ 24;
  if (days == 1) return '昨天';
  if (days < 7) return '$days 天前';
  final date = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final md = '${date.month}月${date.day}日';
  return date.year == now.year ? md : '${date.year}年$md';
}

String fullTime(int? ts) {
  final ms = toMillis(ts);
  if (ms == 0) return '';
  final date = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}

String compact(int? value) {
  final number = value ?? 0;
  if (number < 1000) return '$number';
  if (number < 10000) {
    final text = (number / 1000).toStringAsFixed(1);
    return '${_trimZero(text)}k';
  }
  final text = (number / 10000).toStringAsFixed(1);
  return '${_trimZero(text)}万';
}

String _trimZero(String text) {
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

/// 把 markdown / html 正文压成一句纯文本摘要。
String plainText(String raw, {int max = 120}) {
  var text = raw;
  if (text.isEmpty) return '';
  text = text.replaceAll(RegExp(r'<[^>]*>'), ' ');
  text = text.replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), ' ');
  text = text.replaceAllMapped(
    RegExp(r'\[([^\]]*)\]\([^)]*\)'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');
  text = text.replaceAllMapped(
    RegExp(r'`([^`]*)`'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAll(RegExp(r'^\s{0,3}#{1,6}\s*', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s{0,3}>\s?', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s{0,3}[-*+]\s+', multiLine: true), '');
  text = text.replaceAll(RegExp(r'[*_~]+'), '');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length <= max) return text;
  return '${text.substring(0, max).trimRight()}…';
}
