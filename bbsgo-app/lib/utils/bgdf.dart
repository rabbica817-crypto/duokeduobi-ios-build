/// BGDF1 差分合并 —— 和 bbsgo-web/apkdiff.mjs 逐字段对应：
///
///   头 17 字节：魔数 "BGDF1" + u32 旧大小 + u32 新大小 + u32 保留
///   操作：0x01 COPY(uvarint 偏移, uvarint 长度) —— 从旧文件抄
///        0x02 DATA(uvarint 长度, 字面字节)     —— 直接写入
///        0x00 END                             —— 结束
///
/// 旧包用随机读（62MB 不必整个进内存），新包流式写盘。
/// 这个模块是纯字节搬运，不做任何校验 —— sha256 校验是调用方的事
/// （apk_updater.dart 在合并前后各验一道）。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

Future<void> applyBgdfDelta({
  required File oldFile,
  required Uint8List delta,
  required File outFile,
}) async {
  if (delta.length < 17 || utf8.decode(Uint8List.sublistView(delta, 0, 5)) != 'BGDF1') {
    throw Exception('差分文件损坏（魔数不对）');
  }
  final oldSize = _u32le(delta, 5);
  final newSize = _u32le(delta, 9);
  if (oldSize != await oldFile.length()) {
    throw Exception('差分文件和本机安装包大小对不上');
  }

  final raf = await oldFile.open();
  final sink = outFile.openWrite();
  var pos = 17;

  int readUvarint() {
    var result = 0;
    var shift = 0;
    for (;;) {
      if (pos >= delta.length) throw Exception('差分文件损坏（越界）');
      final byte = delta[pos++];
      result |= (byte & 0x7f) << shift;
      if ((byte & 0x80) == 0) break;
      shift += 7;
      if (shift > 28) throw Exception('差分文件损坏（数字过长）');
    }
    return result;
  }

  try {
    for (;;) {
      if (pos >= delta.length) throw Exception('差分文件损坏（没有结束标记）');
      final op = delta[pos++];
      if (op == 0x00) break;
      if (op == 0x01) {
        final offset = readUvarint();
        final length = readUvarint();
        await raf.setPosition(offset);
        var left = length;
        while (left > 0) {
          final n = left > 1 << 20 ? 1 << 20 : left;
          final chunk = await raf.read(n);
          if (chunk.isEmpty) throw Exception('差分文件损坏（旧包读空）');
          sink.add(chunk);
          left -= chunk.length;
        }
      } else if (op == 0x02) {
        final length = readUvarint();
        if (pos + length > delta.length) throw Exception('差分文件损坏（数据越界）');
        sink.add(Uint8List.sublistView(delta, pos, pos + length));
        pos += length;
      } else {
        throw Exception('差分文件损坏（未知操作 $op）');
      }
    }
  } finally {
    await sink.flush();
    await sink.close();
    await raf.close();
  }

  final actual = await outFile.length();
  if (actual != newSize) {
    throw Exception('合并结果大小不对（$actual != $newSize）');
  }
}

int _u32le(Uint8List bytes, int offset) {
  return bytes[offset] |
      (bytes[offset + 1] << 8) |
      (bytes[offset + 2] << 16) |
      (bytes[offset + 3] << 24);
}
