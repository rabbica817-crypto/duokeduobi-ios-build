import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../api/testserver_api.dart';
import '../models/beta.dart';
import '../services/image_picker.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../pages/login_page.dart';
import 'app_scaffold.dart';

/// 众测反馈表单（共享）。
///
/// 众测专区（BetaSubmitPage）与测试专区（TestFeedbackPage）共用同一套字段、
/// 顺序、提示语与校验规则；两个入口只负责传参数，接口调用按 [fromTestZone]
/// 区分，提交字段与原来保持一致。
class FeedbackForm extends StatefulWidget {
  const FeedbackForm({
    super.key,
    this.fromTestZone = false,
    this.projectId = '',
    this.projectName = '',
    this.projects = const [],
    this.initialProjectId = 'general',
    this.editItem,
    this.initialRevisitOf = '',
  });

  /// 是否来自测试专区（走 TestServerApi，且没有「期望结果」字段）。
  final bool fromTestZone;

  /// 测试专区固定提交到的项目 id。
  final String projectId;

  /// 测试专区展示用的项目名称。
  final String projectName;

  /// 众测专区的可选项目列表。
  final List<BetaProject> projects;

  /// 众测专区默认选中的项目 id。
  final String initialProjectId;

  /// 传入时为「撤回后修改」模式：预填原内容，提交走 update。
  final BetaItemDetail? editItem;

  /// 回访场景：预选要关联的原反馈 id。
  final String initialRevisitOf;

  @override
  State<FeedbackForm> createState() => _FeedbackFormState();
}

/// 表单内的回访选项（两个接口的返回结构不同，这里转成统一结构）。
class _RevisitOption {
  const _RevisitOption({required this.id, required this.title});

  final String id;
  final String title;
}

class _FeedbackFormState extends State<FeedbackForm> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _content = TextEditingController();
  final _steps = TextEditingController();
  final _expect = TextEditingController();
  final _device = TextEditingController();
  final _contact = TextEditingController();

  bool _submitting = false;
  String _projectId = 'general';

  /// 测试服专区的反馈类型：forum（论坛 bug）/ game（游戏 bug）。
  String _kind = 'forum';

  /// 草稿防抖计时器。
  Timer? _draftTimer;

  /// 可选关联的原反馈（回访）
  String _revisitOf = '';
  List<_RevisitOption> _revisits = const [];

  /// 已上传成功的图片 URL（相对路径）。
  final List<String> _images = [];

  /// 正在上传的本地图片路径。
  final List<String> _uploading = [];

  static const int _maxImages = 6;
  static const int _maxImageBytes = 10 * 1024 * 1024; // 10 MB

  bool get _isEdit => widget.editItem != null;

  /// 编辑态 / 回访态不保存草稿，避免把旧内容带到下一次提交。
  bool get _draftEnabled =>
      !_isEdit && widget.initialRevisitOf.isEmpty;

  /// 草稿 key 含模式与项目，互不覆盖。
  String get _draftKey =>
      'feedback.draft.${widget.fromTestZone ? 'ts' : 'beta'}.$_projectId';

  @override
  void initState() {
    super.initState();
    _projectId = widget.editItem?.brief.projectId ??
        (widget.fromTestZone
            ? widget.projectId
            : widget.initialProjectId);
    if (_projectId.isEmpty) _projectId = 'general';
    _revisitOf = widget.initialRevisitOf;
    final edit = widget.editItem;
    if (edit != null) {
      _title.text = edit.brief.title;
      _content.text = edit.content;
      _steps.text = edit.steps;
      _expect.text = edit.expect;
      _device.text = edit.device;
      _contact.text = edit.contact;
      _images.addAll(edit.imageList);
    } else {
      _loadRevisits();
    }
    if (_draftEnabled) {
      for (final controller in [
        _title,
        _content,
        _steps,
        _expect,
        _device,
        _contact,
      ]) {
        controller.addListener(_scheduleDraftSave);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeRestoreDraft());
    }
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _draftTimer = null;
    _title.dispose();
    _content.dispose();
    _steps.dispose();
    _expect.dispose();
    _device.dispose();
    _contact.dispose();
    super.dispose();
  }

  // ─────────────────────────── 草稿 ───────────────────────────

  void _scheduleDraftSave() {
    if (!_draftEnabled) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 400), () {
      _draftTimer = null;
      unawaited(_persistDraft());
    });
  }

  Future<void> _persistDraft() async {
    if (!_draftEnabled) return;
    final title = _title.text;
    final content = _content.text;
    final steps = _steps.text;
    final expect = _expect.text;
    final device = _device.text;
    final contact = _contact.text;
    final hasContent = title.trim().isNotEmpty ||
        content.trim().isNotEmpty ||
        steps.trim().isNotEmpty ||
        expect.trim().isNotEmpty ||
        device.trim().isNotEmpty ||
        contact.trim().isNotEmpty;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!hasContent) {
        await prefs.remove(_draftKey);
        return;
      }
      await prefs.setString(
        _draftKey,
        jsonEncode({
          'title': title,
          'content': content,
          'steps': steps,
          'expect': expect,
          'device': device,
          'contact': contact,
          'kind': _kind,
        }),
      );
    } catch (_) {}
  }

  Future<void> _clearDraft() async {
    _draftTimer?.cancel();
    _draftTimer = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_draftKey);
    } catch (_) {}
  }

  /// 进入表单时恢复未提交的草稿。
  Future<void> _maybeRestoreDraft() async {
    if (!_draftEnabled) return;
    Map<String, dynamic>? data;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_draftKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) data = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (!mounted) return;
    if (data == null) {
      await _clearDraft();
      return;
    }
    final title = data['title'] as String? ?? '';
    final content = data['content'] as String? ?? '';
    final steps = data['steps'] as String? ?? '';
    final expect = data['expect'] as String? ?? '';
    final device = data['device'] as String? ?? '';
    final contact = data['contact'] as String? ?? '';
    final kind = data['kind'] as String? ?? '';
    final hasContent = title.trim().isNotEmpty ||
        content.trim().isNotEmpty ||
        steps.trim().isNotEmpty ||
        expect.trim().isNotEmpty ||
        device.trim().isNotEmpty ||
        contact.trim().isNotEmpty;
    if (!hasContent) {
      await _clearDraft();
      return;
    }
    setState(() {
      _title.text = title;
      _content.text = content;
      _steps.text = steps;
      _expect.text = expect;
      _device.text = device;
      _contact.text = contact;
      if (widget.fromTestZone && (kind == 'forum' || kind == 'game')) {
        _kind = kind;
      }
    });
    _toast('已恢复上次未提交的草稿');
  }

  /// 加载可关联的原反馈：两个专区取数接口不同，这里统一成一种结构。
  Future<void> _loadRevisits() async {
    if (!Session.instance.isLoggedIn) return;
    try {
      final List<_RevisitOption> list;
      if (widget.fromTestZone) {
        final data = await TestServerApi.revisitables();
        list = data
            .map((e) => _RevisitOption(id: e.id, title: e.title))
            .toList();
      } else {
        final page = await BetaApi.list(mine: true);
        list = page.items
            .take(8)
            .map((e) => _RevisitOption(id: e.id, title: e.title))
            .toList();
      }
      if (!mounted) return;
      setState(() => _revisits = list);
    } catch (_) {
      // 拿不到就不显示「关联原反馈」区域
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openLogin() async {
    final ok = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (context) => const LoginPage()));
    if (ok == true && mounted) {
      setState(() {});
      await _loadRevisits();
    }
  }

  Future<void> _pickImage() async {
    if (_images.length + _uploading.length >= _maxImages) {
      _toast('最多 $_maxImages 张图片');
      return;
    }
    final path = await ImagePickerService.pick();
    if (path == null || !mounted) return;

    final size = await ImagePickerService.sizeOf(path);
    if (size > _maxImageBytes) {
      _toast('图片超过 10MB，请换一张');
      return;
    }

    setState(() => _uploading.add(path));
    try {
      final url = await ForumApi.uploadImage(path);
      if (!mounted) return;
      if (url == null || url.isEmpty) {
        _toast('图片上传失败，请重试');
        return;
      }
      setState(() => _images.add(url));
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('图片上传失败，请重试');
    } finally {
      if (mounted) setState(() => _uploading.remove(path));
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_uploading.isNotEmpty) {
      _toast('图片还在上传，稍等一下');
      return;
    }
    if (!Session.instance.isLoggedIn) {
      _openLogin();
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _submitting = true);
    try {
      if (widget.fromTestZone) {
        await TestServerApi.submitFeedback(
          projectId: _projectId,
          title: _title.text.trim(),
          content: _content.text.trim(),
          steps: _steps.text.trim(),
          device: _device.text.trim(),
          contact: _contact.text.trim(),
          images: List.from(_images),
          revisitOf: _revisitOf,
          kind: _kind,
        );
      } else if (_isEdit) {
        await BetaApi.update(
          id: widget.editItem!.brief.id,
          title: _title.text.trim(),
          content: _content.text.trim(),
          projectId: _projectId,
          steps: _steps.text.trim(),
          expect: _expect.text.trim(),
          device: _device.text.trim(),
          contact: _contact.text.trim(),
          images: List.from(_images),
        );
      } else {
        await BetaApi.submit(
          title: _title.text.trim(),
          content: _content.text.trim(),
          projectId: _projectId,
          steps: _steps.text.trim(),
          expect: _expect.text.trim(),
          device: _device.text.trim(),
          contact: _contact.text.trim(),
          images: List.from(_images),
          revisitOf: _revisitOf,
        );
      }
      if (!mounted) return;
      await _clearDraft();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('提交失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final loggedIn = Session.instance.isLoggedIn;

    return AppScaffold(
      appBar: AppBar(
        // 两个专区统一标题；仅「撤回后修改」保持「修改反馈」。
        title: Text(_isEdit ? '修改反馈' : '提交众测反馈'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
      ),
      body: SafeArea(
        top: false,
        child: !loggedIn
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.person_outline_rounded,
                        size: 44,
                        color: palette.text3,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '登录后才能提交反馈',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: palette.text,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _openLogin,
                        child: const Text('去登录'),
                      ),
                    ],
                  ),
                ),
              )
            : Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    /* ---------- 项目区 ---------- */
                    if (widget.fromTestZone) ...[
                      Text(
                        '所属众测项目：${widget.projectName}',
                        style: TextStyle(fontSize: 12.5, color: palette.text3),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '反馈类型',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.text2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text(
                              '论坛 bug',
                              style: TextStyle(fontSize: 12.5),
                            ),
                            selected: _kind == 'forum',
                            onSelected: (_) {
                              setState(() => _kind = 'forum');
                              _scheduleDraftSave();
                            },
                          ),
                          ChoiceChip(
                            label: const Text(
                              '游戏 bug',
                              style: TextStyle(fontSize: 12.5),
                            ),
                            selected: _kind == 'game',
                            onSelected: (_) {
                              setState(() => _kind = 'game');
                              _scheduleDraftSave();
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ] else if (widget.projects.isNotEmpty) ...[
                      Text(
                        '所属众测项目',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.text2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final p in widget.projects)
                            ChoiceChip(
                              label: Text(
                                p.isPrivate ? '🔒 ${p.name}' : p.name,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              selected: _projectId == p.id,
                              onSelected: (_) {
                                setState(() => _projectId = p.id);
                                _scheduleDraftSave();
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],

                    /* ---------- 回访区 ---------- */
                    if (!_isEdit && _revisits.isNotEmpty) ...[
                      Text(
                        '关联原反馈（回访，可选）',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.text2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (_revisitOf.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '提交后会与该原反馈关联，完成回访后原反馈可获得回访积分。',
                            style: TextStyle(fontSize: 11.5, color: palette.text3),
                          ),
                        ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text(
                              '不关联',
                              style: TextStyle(fontSize: 12.5),
                            ),
                            selected: _revisitOf.isEmpty,
                            onSelected: (_) => setState(() => _revisitOf = ''),
                          ),
                          for (final it in _revisits)
                            ChoiceChip(
                              label: Text(
                                it.title,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              selected: _revisitOf == it.id,
                              onSelected: (_) =>
                                  setState(() => _revisitOf = it.id),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],

                    /* ---------- 字段区 ---------- */
                    _field(
                      controller: _title,
                      label: '标题',
                      isRequired: true,
                      hint: '一句话概括问题（至少 4 个字）',
                      maxLines: 1,
                      maxLength: 120,
                      validator: (value) {
                        final text = (value ?? '').trim();
                        if (text.length < 4) return '标题至少 4 个字';
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    _field(
                      controller: _content,
                      label: '问题描述',
                      isRequired: true,
                      hint: '详细描述问题现象、影响范围（至少 10 个字）',
                      maxLines: 6,
                      minLines: 4,
                      maxLength: 5000,
                      validator: (value) {
                        final text = (value ?? '').trim();
                        if (text.length < 10) return '描述至少 10 个字';
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    _field(
                      controller: _steps,
                      label: '复现步骤（选填）',
                      hint: '按 1、2、3 描述怎么触发这个问题',
                      maxLines: 4,
                      maxLength: 2000,
                    ),
                    const SizedBox(height: 12),
                    if (!widget.fromTestZone) ...[
                      _field(
                        controller: _expect,
                        label: '期望结果（选填）',
                        hint: '你希望它应该是什么样',
                        maxLines: 2,
                        maxLength: 1000,
                      ),
                      const SizedBox(height: 12),
                    ],
                    _field(
                      controller: _device,
                      label: '设备信息（选填）',
                      hint: '手机型号 / 系统版本 / App 版本',
                      maxLines: 1,
                      maxLength: 200,
                    ),
                    const SizedBox(height: 12),
                    _field(
                      controller: _contact,
                      label: '联系方式（选填）',
                      hint: 'QQ / 微信等，方便管理员回访（仅自己和管理员可见）',
                      maxLines: 1,
                      maxLength: 200,
                    ),

                    /* ---------- 图片区 ---------- */
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Icon(Icons.image_outlined,
                            size: 16, color: palette.text2),
                        const SizedBox(width: 6),
                        Text(
                          '截图（选填）',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: palette.text2,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${_images.length}/$_maxImages',
                          style:
                              TextStyle(fontSize: 12, color: palette.text3),
                        ),
                        const Spacer(),
                        OutlinedButton.icon(
                          onPressed:
                              (_images.length + _uploading.length) >=
                                      _maxImages
                                  ? null
                                  : _pickImage,
                          icon: const Icon(Icons.add_photo_alternate_outlined,
                              size: 16),
                          label: const Text('添加图片',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '支持 JPG / PNG，单张不超过 10MB',
                        style: TextStyle(fontSize: 11.5, color: palette.text3),
                      ),
                    ),
                    if (_images.isNotEmpty || _uploading.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final url in _images)
                            _FeedbackThumb(
                              url: url,
                              onRemove: () =>
                                  setState(() => _images.remove(url)),
                            ),
                          for (final _ in _uploading)
                            Container(
                              width: 80,
                              height: 80,
                              decoration: BoxDecoration(
                                color: palette.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: palette.line),
                              ),
                              child: Center(
                                child: SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: palette.primary,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 12),
                    Text(
                      '提交后管理员会审核并发放积分奖励，处理进度会通过系统通知推送。',
                      style: TextStyle(fontSize: 12, color: palette.text3),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: Text(_submitting ? '提交中…' : '提交反馈'),
                    ),
                    SizedBox(height: bottomSafeInset(context)),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    bool isRequired = false,
    int maxLines = 1,
    int? minLines,
    int? maxLength,
    String? Function(String?)? validator,
  }) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: label,
            children: [
              // 必填字段统一在标题后标 *
              if (isRequired)
                TextSpan(
                  text: ' *',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: palette.text2,
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          minLines: minLines,
          maxLength: maxLength,
          validator: validator,
          style: TextStyle(fontSize: 14.5, color: palette.text),
          decoration: InputDecoration(
            hintText: hint,
            counterText: '',
          ),
        ),
      ],
    );
  }
}

/// 已上传图片的缩略图（可删除）。
class _FeedbackThumb extends StatelessWidget {
  const _FeedbackThumb({required this.url, required this.onRemove});

  final String url;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final full = ApiConfig.media(url);
    return SizedBox(
      width: 80,
      height: 80,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                full,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  color: palette.surface,
                  child:
                      Icon(Icons.broken_image_outlined, color: palette.text3),
                ),
              ),
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 20,
                height: 20,
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  shape: BoxShape.circle,
                ),
                child:
                    const Icon(Icons.close, size: 14, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
