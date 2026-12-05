import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../models/json.dart';
import '../services/image_picker.dart';
import '../theme/app_theme.dart';
import '../theme/festival_theme.dart';
import '../widgets/app_scaffold.dart';

/// 活动管理三件套 + 节日调试（3.6.0）。
///
/// 全部走 /admin-api/activity/*，和网页版后台操作的是同一份数据：
///   - 横幅：网络托管图片，增删改 + 排序 + 可见范围
///   - 问卷：题目配置 + 提交统计 + CSV 导出
///   - 禁言：本地兜底名单（bbs-go 没有禁言接口）
///   - 节日：只读展示内置的 4 套节日主题与今天是否生效

/* ================= 公共小工具 ================= */

String _two(int n) => n.toString().padLeft(2, '0');

String _fmtDay(int ms) {
  if (ms <= 0) return '未设置';
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${dt.year}-${_two(dt.month)}-${_two(dt.day)}';
}

String _fmtDateTime(int ms) {
  if (ms <= 0) return '未设置';
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${dt.year}-${_two(dt.month)}-${_two(dt.day)} ${_two(dt.hour)}:${_two(dt.minute)}';
}

/// 选一张本地图片。Windows 走系统文件对话框，Android 走原生通道。
Future<String?> _pickImagePath() async {
  if (!Platform.isWindows) return ImagePickerService.pick();
  try {
    const script = r'''
Add-Type -AssemblyName System.Windows.Forms
$d = New-Object System.Windows.Forms.OpenFileDialog
$d.Filter = "图片|*.jpg;*.jpeg;*.png;*.webp;*.gif"
$d.Title = "选择图片"
if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Write-Output $d.FileName }
''';
    final r = await Process.run(
      'powershell',
      ['-NoProfile', '-STA', '-Command', script],
    );
    final path = r.stdout.toString().trim();
    if (path.isEmpty) return null;
    final f = File(path);
    if (!await f.exists()) return null;
    return path;
  } catch (_) {
    return null;
  }
}

/// 本地图片 → data URL（服务端只接受 3MB 以内的 jpg/png/webp/gif）。
Future<String?> _imageToDataUrl(String path) async {
  try {
    final bytes = await File(path).readAsBytes();
    if (bytes.length > 3 * 1024 * 1024) return null;
    final ext = path.toLowerCase().split('.').last;
    final mime = ext == 'png'
        ? 'image/png'
        : ext == 'webp'
            ? 'image/webp'
            : ext == 'gif'
                ? 'image/gif'
                : 'image/jpeg';
    return 'data:$mime;base64,${base64Encode(bytes)}';
  } catch (_) {
    return null;
  }
}

/// 把横幅图片字段转成可显示的 Widget。data URL 走内存解码，服务端路径走网络图。
Widget _bannerImage(String image, double height) {
  if (image.startsWith('data:')) {
    final comma = image.indexOf(',');
    if (comma > 0) {
      try {
        final bytes = base64Decode(image.substring(comma + 1));
        return Image.memory(bytes, height: height, fit: BoxFit.cover);
      } catch (_) {}
    }
    return SizedBox(height: height);
  }
  if (image.isEmpty) return SizedBox(height: height);
  return CachedNetworkImage(
    imageUrl: ApiConfig.serviceMedia(image),
    height: height,
    fit: BoxFit.cover,
    errorWidget: (_, _, _) => SizedBox(height: height),
  );
}

Widget _msgBox(String? msg, AppPalette palette) {
  if (msg == null) return const SizedBox.shrink();
  final ok = msg.startsWith('已') || msg.startsWith('保存') || msg.startsWith('导出');
  return Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: (ok ? Colors.green : Colors.red).withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: (ok ? Colors.green : Colors.red).withValues(alpha: 0.3),
      ),
    ),
    child: Text(
      msg,
      style: TextStyle(
        fontSize: 12.5,
        color: ok ? Colors.green.shade700 : Colors.red.shade700,
      ),
    ),
  );
}

InputDecoration _dec(String hint) => InputDecoration(
      hintText: hint,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    );

String _readPath(Map<String, dynamic> m, String k) => jString(m[k]);

/* ================= 横幅管理 ================= */

class BannerAdminTab extends StatefulWidget {
  const BannerAdminTab({super.key});

  @override
  State<BannerAdminTab> createState() => _BannerAdminTabState();
}

class _BannerAdminTabState extends State<BannerAdminTab> {
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _msg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await ShopApi.adminBanners();
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _msg = e is ApiException ? e.message : '加载失败';
        _loading = false;
      });
    }
  }

  Future<void> _openEditor([Map<String, dynamic>? item]) async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _BannerEditorDialog(initial: item),
    );
    if (body == null) return;
    try {
      await ShopApi.saveBanner(body);
      if (!mounted) return;
      setState(() => _msg = '已保存');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = e is ApiException ? e.message : '保存失败');
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除横幅'),
        content: Text('确定删除「${_readPath(item, 'title').isEmpty ? item['id'] : _readPath(item, 'title')}」？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ShopApi.deleteBanner(_readPath(item, 'id'));
      if (!mounted) return;
      setState(() => _msg = '已删除');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = e is ApiException ? e.message : '删除失败');
    }
  }

  Future<void> _move(int index, int delta) async {
    final next = index + delta;
    if (next < 0 || next >= _items.length) return;
    final list = List<Map<String, dynamic>>.from(_items);
    final item = list.removeAt(index);
    list.insert(next, item);
    setState(() => _items = list);
    try {
      await ShopApi.reorderBanners(
        [for (final b in list) _readPath(b, 'id')],
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = e is ApiException ? e.message : '排序失败');
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomSafeInset(context) + 32),
      children: [
        _msgBox(_msg, palette),
        Row(
          children: [
            Expanded(
              child: Text(
                '首页横幅（网络托管，共 ${_items.length} 条）',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.text2,
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('新增横幅', style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '图片托管在 /activity-api/file/，包体不内置任何横幅素材。',
          style: TextStyle(fontSize: 12, color: palette.text3),
        ),
        const SizedBox(height: 12),
        if (_items.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.line),
            ),
            child: Text('还没有横幅', style: TextStyle(color: palette.text3)),
          )
        else
          for (var i = 0; i < _items.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(12)),
                    child: SizedBox(
                      width: double.infinity,
                      child: _bannerImage(_readPath(_items[i], 'image'), 110),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _readPath(_items[i], 'title').isEmpty
                                    ? '（无标题）'
                                    : _readPath(_items[i], 'title'),
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: palette.text,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${jBool(_items[i]['enabled']) ? '启用' : '停用'} · 排序 ${jInt(_items[i]['order'])}'
                                '${jString(_items[i]['linkUrl']).isEmpty ? '' : ' · 有跳转'}',
                                style: TextStyle(
                                    fontSize: 11.5, color: palette.text3),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '上移',
                          onPressed: i == 0 ? null : () => _move(i, -1),
                          icon: const Icon(Icons.keyboard_arrow_up_rounded),
                        ),
                        IconButton(
                          tooltip: '下移',
                          onPressed:
                              i == _items.length - 1 ? null : () => _move(i, 1),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                        IconButton(
                          tooltip: '编辑',
                          onPressed: () => _openEditor(_items[i]),
                          icon: const Icon(Icons.edit_outlined, size: 20),
                        ),
                        IconButton(
                          tooltip: '删除',
                          onPressed: () => _delete(_items[i]),
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 20, color: Colors.red),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _BannerEditorDialog extends StatefulWidget {
  const _BannerEditorDialog({this.initial});

  final Map<String, dynamic>? initial;

  @override
  State<_BannerEditorDialog> createState() => _BannerEditorDialogState();
}

class _BannerEditorDialogState extends State<_BannerEditorDialog> {
  late final TextEditingController _title;
  late final TextEditingController _link;
  late final TextEditingController _order;
  late final TextEditingController _userIds;
  String _image = '';
  bool _enabled = true;
  DateTime? _start;
  DateTime? _end;
  final Set<String> _roles = {};
  bool _busy = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    final m = widget.initial ?? const <String, dynamic>{};
    _title = TextEditingController(text: jString(m['title']));
    _link = TextEditingController(text: jString(m['linkUrl']));
    _order = TextEditingController(text: jInt(m['order']).toString());
    _userIds = TextEditingController(
      text: jStringList(m['visibleUserIds']).join(', '),
    );
    _image = jString(m['image']);
    _enabled = m['enabled'] == null ? true : jBool(m['enabled']);
    _roles.addAll(jStringList(m['visibleRoles']));
    final start = jInt(m['startTime']);
    final end = jInt(m['endTime']);
    if (start > 0) _start = DateTime.fromMillisecondsSinceEpoch(start);
    if (end > 0) _end = DateTime.fromMillisecondsSinceEpoch(end);
  }

  @override
  void dispose() {
    _title.dispose();
    _link.dispose();
    _order.dispose();
    _userIds.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final path = await _pickImagePath();
    if (path == null) return;
    final dataUrl = await _imageToDataUrl(path);
    if (!mounted) return;
    if (dataUrl == null) {
      setState(() => _err = '图片格式不支持，或超过 3MB');
      return;
    }
    setState(() {
      _image = dataUrl;
      _err = null;
    });
  }

  Future<void> _pickDate({required bool isStart}) async {
    final now = DateTime.now();
    final base = (isStart ? _start : _end) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _start = picked;
      } else {
        _end = DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
      }
    });
  }

  void _submit() {
    if (_busy) return;
    if (_image.trim().isEmpty) {
      setState(() => _err = '请先选择横幅图片');
      return;
    }
    final ids = _userIds.text
        .split(RegExp(r'[,，\s]+'))
        .map((x) => x.trim())
        .where((x) => x.isNotEmpty)
        .toList();
    setState(() {
      _busy = true;
      _err = null;
    });
    final body = <String, dynamic>{
      if (widget.initial != null) 'id': jString(widget.initial!['id']),
      'image': _image,
      'title': _title.text.trim(),
      'linkUrl': _link.text.trim(),
      'order': int.tryParse(_order.text.trim()) ?? 0,
      'enabled': _enabled,
      'startTime': _start?.millisecondsSinceEpoch ?? 0,
      'endTime': _end?.millisecondsSinceEpoch ?? 0,
      'visibleRoles': _roles.toList(),
      'visibleUserIds': ids,
    };
    Navigator.pop(context, body);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AlertDialog(
      title: Text(widget.initial == null ? '新增横幅' : '编辑横幅'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 110,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: palette.surface2,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: _bannerImage(_image, 110),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.upload_file_rounded, size: 18),
                label: const Text('选择图片（≤3MB）'),
              ),
              const SizedBox(height: 12),
              TextField(controller: _title, decoration: _dec('标题（可空）')),
              const SizedBox(height: 8),
              TextField(controller: _link, decoration: _dec('跳转链接（可空）')),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: TextField(
                      controller: _order,
                      keyboardType: TextInputType.number,
                      decoration: _dec('排序'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('启用', style: TextStyle(fontSize: 13)),
                      value: _enabled,
                      onChanged: (v) => setState(() => _enabled = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text('可见范围（都不选 = 所有人）',
                  style: TextStyle(fontSize: 12, color: palette.text3)),
              Row(
                children: [
                  for (final role in const [
                    ('owner', '站长'),
                    ('admin', '管理员'),
                  ])
                    Expanded(
                      child: CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(role.$2,
                            style: const TextStyle(fontSize: 13)),
                        value: _roles.contains(role.$1),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            _roles.add(role.$1);
                          } else {
                            _roles.remove(role.$1);
                          }
                        }),
                      ),
                    ),
                ],
              ),
              TextField(
                controller: _userIds,
                decoration: _dec('指定用户 ID（逗号分隔，可空）'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _pickDate(isStart: true),
                      child: Text('开始：${_fmtDay(_start?.millisecondsSinceEpoch ?? 0)}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _pickDate(isStart: false),
                      child: Text('结束：${_fmtDay(_end?.millisecondsSinceEpoch ?? 0)}'),
                    ),
                  ),
                ],
              ),
              if (_err != null) ...[
                const SizedBox(height: 8),
                Text(_err!,
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/* ================= 问卷管理 ================= */

class SurveyAdminTab extends StatefulWidget {
  const SurveyAdminTab({super.key});

  @override
  State<SurveyAdminTab> createState() => _SurveyAdminTabState();
}

class _SurveyAdminTabState extends State<SurveyAdminTab> {
  Map<String, dynamic>? _activity;
  List<Map<String, dynamic>> _questions = [];
  int _total = 0;
  bool _loading = true;
  bool _busy = false;
  String? _msg;

  late final TextEditingController _title = TextEditingController();
  late final TextEditingController _subtitle = TextEditingController();
  late final TextEditingController _desc = TextEditingController();
  bool _open = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await ShopApi.adminSurvey();
      if (!mounted) return;
      final act = jMap(data['activity']);
      setState(() {
        _activity = act;
        _total = jInt(data['total']);
        _questions = jList(act['questions'])
            .whereType<Map<String, dynamic>>()
            .map((q) => Map<String, dynamic>.from(q))
            .toList();
        _title.text = jString(act['title']);
        _subtitle.text = jString(act['subtitle']);
        _desc.text = jString(act['desc']);
        _open = jBool(act['open']);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _msg = e is ApiException ? e.message : '加载失败';
        _loading = false;
      });
    }
  }

  Future<void> _editQuestion(int index) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _QuestionEditorDialog(
        initial: index >= 0 ? _questions[index] : null,
        index: _questions.length,
        // 显示条件只能依赖当前题之前的题。
        priorQuestions: index >= 0
            ? _questions.take(index).toList()
            : List<Map<String, dynamic>>.from(_questions),
      ),
    );
    if (result == null) return;
    setState(() {
      if (index >= 0) {
        _questions[index] = result;
      } else {
        _questions.add(result);
      }
    });
  }

  Future<void> _save() async {
    final act = _activity;
    if (act == null || _busy) return;
    if (_questions.isEmpty) {
      setState(() => _msg = '至少保留一道题');
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      await ShopApi.saveSurvey({
        'activityId': jString(act['id']),
        'title': _title.text.trim(),
        'subtitle': _subtitle.text.trim(),
        'desc': _desc.text.trim(),
        'open': _open,
        'questions': _questions,
      });
      if (!mounted) return;
      setState(() => _msg = '已保存');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = e is ApiException ? e.message : '保存失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    final act = _activity;
    if (act == null) return;
    try {
      final csv = await ShopApi.exportSurveyCsv(jString(act['id']));
      if (!mounted) return;
      final path = await _saveCsv(csv);
      if (!mounted) return;
      setState(() => _msg = '已导出到 $path');
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = e is ApiException ? e.message : '导出失败');
    }
  }

  Future<String> _saveCsv(String content) async {
    Directory dir = Directory.systemTemp;
    if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'] ?? '';
      final downloads = Directory('$home\\Downloads');
      if (home.isNotEmpty && await downloads.exists()) dir = downloads;
    }
    final now = DateTime.now();
    final name =
        'survey_${now.year}${_two(now.month)}${_two(now.day)}_${_two(now.hour)}${_two(now.minute)}.csv';
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    await file.writeAsString(content, flush: true);
    return file.path;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_activity == null) {
      return Center(child: Text(_msg ?? '没有问卷活动', style: TextStyle(color: palette.text3)));
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomSafeInset(context) + 32),
      children: [
        _msgBox(_msg, palette),
        Row(
          children: [
            Expanded(
              child: Text('已提交 $_total 份',
                  style: TextStyle(fontSize: 12.5, color: palette.text3)),
            ),
            OutlinedButton.icon(
              onPressed: _export,
              icon: const Icon(Icons.download_rounded, size: 17),
              label: const Text('导出 CSV', style: TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(controller: _title, decoration: _dec('问卷标题')),
        const SizedBox(height: 8),
        TextField(controller: _subtitle, decoration: _dec('副标题')),
        const SizedBox(height: 8),
        TextField(
          controller: _desc,
          maxLines: 3,
          decoration: _dec('说明文字'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('开放填写', style: TextStyle(fontSize: 13)),
          value: _open,
          onChanged: (v) => setState(() => _open = v),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text('题目（${_questions.length}）',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.text2)),
            ),
            TextButton.icon(
              onPressed: () => _editQuestion(-1),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('添加题目', style: TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
        for (var i = 0; i < _questions.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.line),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${i + 1}. ${jString(_questions[i]['title'])}',
                        style: TextStyle(fontSize: 13, color: palette.text),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${_typeLabel(jString(_questions[i]['type']))}'
                        '${jBool(_questions[i]['required']) ? ' · 必答' : ''}'
                        '${jStringList(_questions[i]['options']).isEmpty ? '' : ' · ${jStringList(_questions[i]['options']).join(' / ')}'}',
                        style:
                            TextStyle(fontSize: 11.5, color: palette.text3),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '编辑',
                  onPressed: () => _editQuestion(i),
                  icon: const Icon(Icons.edit_outlined, size: 19),
                ),
                IconButton(
                  tooltip: '删除',
                  onPressed: () => setState(() => _questions.removeAt(i)),
                  icon: const Icon(Icons.delete_outline_rounded,
                      size: 19, color: Colors.red),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? '保存中…' : '保存问卷配置'),
        ),
      ],
    );
  }

  String _typeLabel(String type) {
    if (type == 'multi') return '多选';
    if (type == 'text') return '填空';
    if (type == 'rating') return '评分';
    return '单选';
  }
}

/// 显示条件的比较方式（全部用文字，避免新增图标）。
const Map<String, String> _showIfOpLabels = {
  'eq': '等于',
  'ne': '不等于',
  'in': '包含任一',
  'notIn': '不包含',
};

/// 评分题的固定取值。
const List<String> _ratingChoices = ['1', '2', '3', '4', '5'];

class _QuestionEditorDialog extends StatefulWidget {
  const _QuestionEditorDialog({
    this.initial,
    required this.index,
    this.priorQuestions = const [],
  });

  final Map<String, dynamic>? initial;
  final int index;

  /// 当前题之前的题，作为显示条件的依赖候选项。
  final List<Map<String, dynamic>> priorQuestions;

  @override
  State<_QuestionEditorDialog> createState() => _QuestionEditorDialogState();
}

class _QuestionEditorDialogState extends State<_QuestionEditorDialog> {
  late final TextEditingController _title;
  late final TextEditingController _options;
  late final TextEditingController _placeholder;
  late String _type;
  late bool _required;
  late final TextEditingController _maxSelect;

  /// 显示条件：是否启用、依赖题、比较方式、条件值。
  bool _showIfOn = false;
  String? _depId;
  String _depOp = 'eq';
  final Set<String> _depValues = {};
  String? _err;

  /// 只有之前的单选 / 多选 / 评分题能作为依赖题。
  List<Map<String, dynamic>> get _candidates => [
        for (final q in widget.priorQuestions)
          if (_isConditionType(jString(q['type'])) &&
              jString(q['id']).isNotEmpty)
            q,
      ];

  static bool _isConditionType(String type) =>
      type == 'single' || type == 'multi' || type == 'rating';

  /// 多选支持相交/不相交，其余按字符串比较。
  static List<String> _opsForType(String type) =>
      type == 'multi' ? const ['in', 'notIn'] : const ['eq', 'ne'];

  Map<String, dynamic>? _candidateById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final q in _candidates) {
      if (jString(q['id']) == id) return q;
    }
    return null;
  }

  /// 依赖题的取值：评分固定 1..5，其余用选项文本。
  List<String> _valuesForDep(Map<String, dynamic>? dep) {
    if (dep == null) return const [];
    if (jString(dep['type']) == 'rating') return _ratingChoices;
    return jStringList(dep['options']);
  }

  void _onDepChanged(String? id) {
    setState(() {
      _depId = id;
      _depValues.clear();
      _err = null;
      final ops = _opsForType(jString(_candidateById(id)?['type']));
      if (!ops.contains(_depOp)) _depOp = ops.first;
    });
  }

  @override
  void initState() {
    super.initState();
    final m = widget.initial ?? const <String, dynamic>{};
    _title = TextEditingController(text: jString(m['title']));
    _options = TextEditingController(
      text: jStringList(m['options']).join('\n'),
    );
    _placeholder = TextEditingController(text: jString(m['placeholder']));
    _type = jString(m['type']).isEmpty ? 'single' : jString(m['type']);
    _required = m['required'] == null ? true : jBool(m['required']);
    _maxSelect = TextEditingController(
      text: jInt(m['maxSelect'], 1).toString(),
    );
    // 回填显示条件：依赖题已不存在时按无条件处理。
    final rawShowIf = m['showIf'];
    if (rawShowIf is Map) {
      final cond = jMap(rawShowIf);
      final dep = _candidateById(jString(cond['questionId']));
      if (dep != null) {
        _showIfOn = true;
        _depId = jString(dep['id']);
        final ops = _opsForType(jString(dep['type']));
        final op = jString(cond['op']);
        _depOp = ops.contains(op) ? op : ops.first;
        final allowed = _valuesForDep(dep);
        _depValues.addAll(
          jStringList(cond['values']).where(allowed.contains),
        );
      }
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _options.dispose();
    _placeholder.dispose();
    _maxSelect.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final hasOptions = _type == 'single' || _type == 'multi';
    final options = hasOptions
        ? _options.text
            .split('\n')
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty)
            .toList()
        : <String>[];
    if (hasOptions && options.length < 2) return;

    // 显示条件不完整时不允许保存。
    Map<String, dynamic>? showIf;
    if (_showIfOn) {
      final dep = _candidateById(_depId);
      if (dep == null) {
        setState(() => _err = '请选择显示条件的依赖题');
        return;
      }
      final values = [
        for (final value in _valuesForDep(dep))
          if (_depValues.contains(value)) value,
      ];
      if (values.isEmpty) {
        setState(() => _err = '请至少选择一个条件值');
        return;
      }
      showIf = {
        'questionId': jString(dep['id']),
        'op': _depOp,
        'values': values,
      };
    }

    Navigator.pop(context, <String, dynamic>{
      'id': jString(widget.initial?['id']).isEmpty
          ? 'q${widget.index + 1}'
          : jString(widget.initial!['id']),
      'type': _type,
      'title': title,
      'options': options,
      'required': _required,
      'maxSelect': _type == 'multi'
          ? (int.tryParse(_maxSelect.text.trim()) ?? options.length)
          : 1,
      'placeholder': _placeholder.text.trim(),
      // 无条件时显式写 null，方便后端按契约覆盖旧配置。
      'showIf': showIf,
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AlertDialog(
      title: Text(widget.initial == null ? '添加题目' : '编辑题目'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(controller: _title, decoration: _dec('题目标题')),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: _dec('题型'),
                items: const [
                  DropdownMenuItem(value: 'single', child: Text('单选')),
                  DropdownMenuItem(value: 'multi', child: Text('多选')),
                  DropdownMenuItem(value: 'text', child: Text('填空')),
                  DropdownMenuItem(value: 'rating', child: Text('评分')),
                ],
                onChanged: (v) => setState(() => _type = v ?? 'single'),
              ),
              if (_type == 'single' || _type == 'multi') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _options,
                  maxLines: 6,
                  decoration: _dec('选项（每行一个，至少 2 个）'),
                ),
              ],
              if (_type == 'multi') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _maxSelect,
                  keyboardType: TextInputType.number,
                  decoration: _dec('最多可选数量'),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _placeholder,
                decoration: _dec('填空提示语（仅填空题）'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('必答', style: TextStyle(fontSize: 13)),
                value: _required,
                onChanged: (v) => setState(() => _required = v),
              ),
              const Divider(height: 20),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title:
                    const Text('显示条件（可选）', style: TextStyle(fontSize: 13)),
                subtitle: Text(
                  '满足条件时才显示本题；隐藏题不校验必答、不提交',
                  style: TextStyle(fontSize: 11.5, color: palette.text3),
                ),
                value: _showIfOn,
                onChanged: (v) => setState(() {
                  _showIfOn = v;
                  _err = null;
                  if (!v) {
                    _depId = null;
                    _depValues.clear();
                  }
                }),
              ),
              if (_showIfOn) ...[
                if (_candidates.isEmpty)
                  Text(
                    '前面还没有可选的依赖题（单选 / 多选 / 评分）',
                    style: TextStyle(fontSize: 12, color: Colors.red.shade400),
                  )
                else ...[
                  DropdownButtonFormField<String>(
                    initialValue: _depId,
                    isExpanded: true,
                    decoration: _dec('依赖题（只能选前面的题）'),
                    items: [
                      for (final q in _candidates)
                        DropdownMenuItem(
                          value: jString(q['id']),
                          child: Text(
                            jString(q['title']).isEmpty
                                ? '（未命名题目）'
                                : jString(q['title']),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _onDepChanged,
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    // 切换依赖题后强制重建，避免沿用上一题的比较方式。
                    key: ValueKey('showif-op-${_depId ?? ''}'),
                    initialValue: _depOp,
                    decoration: _dec('比较方式'),
                    items: [
                      for (final op in _opsForType(
                        jString(_candidateById(_depId)?['type']),
                      ))
                        DropdownMenuItem(
                          value: op,
                          child: Text(_showIfOpLabels[op] ?? op),
                        ),
                    ],
                    onChanged: (v) => setState(() => _depOp = v ?? _depOp),
                  ),
                  const SizedBox(height: 8),
                  Text('条件值（可多选）',
                      style: TextStyle(fontSize: 12, color: palette.text3)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final value in _valuesForDep(_candidateById(_depId)))
                        FilterChip(
                          label:
                              Text(value, style: const TextStyle(fontSize: 12)),
                          selected: _depValues.contains(value),
                          showCheckmark: false,
                          onSelected: (on) => setState(() {
                            _err = null;
                            if (on) {
                              _depValues.add(value);
                            } else {
                              _depValues.remove(value);
                            }
                          }),
                        ),
                    ],
                  ),
                ],
                if (_err != null) ...[
                  const SizedBox(height: 8),
                  Text(_err!,
                      style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
              Text('ID：${jString(widget.initial?['id']).isEmpty ? '自动生成' : jString(widget.initial!['id'])}',
                  style: TextStyle(fontSize: 11.5, color: palette.text3)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('确定')),
      ],
    );
  }
}

/* ================= 禁言管理 ================= */

class MuteAdminTab extends StatefulWidget {
  const MuteAdminTab({super.key});

  @override
  State<MuteAdminTab> createState() => _MuteAdminTabState();
}

class _MuteAdminTabState extends State<MuteAdminTab> {
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _msg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await ShopApi.adminMutes();
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _msg = e is ApiException ? e.message : '加载失败';
        _loading = false;
      });
    }
  }

  Future<void> _add() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _MuteDialog(),
    );
    if (result == null) return;
    try {
      await ShopApi.muteUser(
        userId: jString(result['userId']),
        days: jInt(result['days'], 7),
        reason: jString(result['reason']),
        nickname: jString(result['nickname']),
      );
      if (!mounted) return;
      setState(() => _msg = '已禁言');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = e is ApiException ? e.message : '操作失败');
    }
  }

  Future<void> _release(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('解除禁言'),
        content: Text('确定解除「${jString(item['nickname']).isEmpty ? item['userId'] : jString(item['nickname'])}」的禁言？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('解除')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ShopApi.unmuteUser(jString(item['userId']));
      if (!mounted) return;
      setState(() => _msg = '已解除');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = e is ApiException ? e.message : '操作失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomSafeInset(context) + 32),
      children: [
        _msgBox(_msg, palette),
        Row(
          children: [
            Expanded(
              child: Text('禁言名单（本地兜底）',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.text2)),
            ),
            FilledButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.person_off_outlined, size: 18),
              label: const Text('新增禁言', style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '禁言由代理层拦截发帖/评论/编辑，bbs-go 本身没有禁言接口。',
          style: TextStyle(fontSize: 12, color: palette.text3),
        ),
        const SizedBox(height: 12),
        if (_items.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.line),
            ),
            child: Text('当前没有被禁言的用户',
                style: TextStyle(color: palette.text3)),
          )
        else
          for (final m in _items)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: palette.line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          jString(m['nickname']).isEmpty
                              ? jString(m['userId'])
                              : jString(m['nickname']),
                          style: TextStyle(fontSize: 13, color: palette.text),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${jBool(m['active']) ? '生效中' : '已过期'} · 至 ${_fmtDateTime(jInt(m['until']))}'
                          '${jString(m['reason']).isEmpty ? '' : ' · ${jString(m['reason'])}'}',
                          style:
                              TextStyle(fontSize: 11.5, color: palette.text3),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _release(m),
                    child: const Text('解除',
                        style: TextStyle(fontSize: 12.5, color: Colors.red)),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _MuteDialog extends StatefulWidget {
  const _MuteDialog();

  @override
  State<_MuteDialog> createState() => _MuteDialogState();
}

class _MuteDialogState extends State<_MuteDialog> {
  final _search = TextEditingController();
  final _days = TextEditingController(text: '7');
  final _reason = TextEditingController();
  List<AdminUserRow> _found = const [];
  AdminUserRow? _picked;
  bool _searching = false;

  @override
  void dispose() {
    _search.dispose();
    _days.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _doSearch() async {
    setState(() => _searching = true);
    try {
      final list = await ShopApi.searchUsers(_search.text.trim());
      if (!mounted) return;
      setState(() {
        _found = list;
        _searching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AlertDialog(
      title: const Text('新增禁言'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      decoration: _dec('搜昵称或用户名'),
                      onSubmitted: (_) => _doSearch(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _searching ? null : _doSearch,
                    child: Text(_searching ? '搜…' : '搜索'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_picked != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: palette.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('已选择：${_picked!.display}',
                      style: TextStyle(fontSize: 12.5, color: palette.primary)),
                )
              else if (_found.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final u in _found)
                        ListTile(
                          dense: true,
                          title: Text(u.display,
                              style: const TextStyle(fontSize: 13)),
                          subtitle: Text(u.username,
                              style: TextStyle(
                                  fontSize: 11.5, color: palette.text3)),
                          onTap: () => setState(() => _picked = u),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: _days,
                      keyboardType: TextInputType.number,
                      decoration: _dec('天数'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _reason,
                      decoration: _dec('原因（可空）'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (_picked == null) return;
            final days = int.tryParse(_days.text.trim()) ?? 7;
            Navigator.pop(context, <String, dynamic>{
              'userId': _picked!.idEncode,
              'nickname': _picked!.display,
              'days': days < 1 ? 1 : days,
              'reason': _reason.text.trim(),
            });
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}

/* ================= 节日调试 ================= */

class FestivalDebugTab extends StatefulWidget {
  const FestivalDebugTab({super.key});

  @override
  State<FestivalDebugTab> createState() => _FestivalDebugTabState();
}

class _FestivalDebugTabState extends State<FestivalDebugTab> {
  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final now = DateTime.now();
    final active = resolveFestival(now);
    final rules = <FestivalKind, String>{
      FestivalKind.daxue: '12/7',
      FestivalKind.gongji: '12/13',
      FestivalKind.dongzhi: '12/22',
      FestivalKind.shengdan: '12/24–25',
    };

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomSafeInset(context) + 32),
      children: [
        Text(
          '今天：${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
          style: TextStyle(fontSize: 13, color: palette.text2),
        ),
        const SizedBox(height: 4),
        Text(
          active == null ? '今日无节日主题，使用用户自选主题' : '今日生效：${active.label}',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: active == null ? palette.text3 : palette.primary,
          ),
        ),
        const SizedBox(height: 14),
        for (final theme in kFestivalThemes)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: active?.kind == theme.kind
                    ? palette.primary
                    : palette.line,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: theme.paletteFor(Theme.of(context).brightness).primary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${theme.label} · ${rules[theme.kind] ?? ''}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: palette.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          if (theme.grayscale) '全站灰度',
                          if (theme.snow) '飘雪',
                          if (!theme.grayscale && !theme.snow) '仅换配色',
                          '内置包体，不可关闭',
                        ].join(' · '),
                        style: TextStyle(fontSize: 11.5, color: palette.text3),
                      ),
                    ],
                  ),
                ),
                if (active?.kind == theme.kind)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: palette.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('生效中',
                        style:
                            TextStyle(fontSize: 11, color: palette.primary)),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Text(
          '节日主题按设备本地日期自动生效，覆盖用户自选主题；过完当天自动恢复。',
          style: TextStyle(fontSize: 12, color: palette.text3),
        ),
      ],
    );
  }
}
