import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../api/config.dart';
import '../models/beta.dart';
import '../services/image_picker.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import 'login_page.dart';

/// 提交 / 修改众测反馈。
///
/// 传入 [editItem] 时为「撤回后修改」模式：表单预填原内容，提交走 update。
class BetaSubmitPage extends StatefulWidget {
  const BetaSubmitPage({
    super.key,
    this.projects = const [],
    this.initialProjectId = 'general',
    this.editItem,
    this.revisitOf = '',
  });

  final List<BetaProject> projects;
  final String initialProjectId;
  final BetaItemDetail? editItem;

  /// 回访场景：预选要关联的原反馈 id。
  final String revisitOf;

  @override
  State<BetaSubmitPage> createState() => _BetaSubmitPageState();
}

class _BetaSubmitPageState extends State<BetaSubmitPage> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _content = TextEditingController();
  final _steps = TextEditingController();
  final _expect = TextEditingController();
  final _device = TextEditingController();
  final _contact = TextEditingController();

  bool _submitting = false;
  String _projectId = 'general';

  /// 可选关联的原反馈（回访）
  String _revisitOf = '';
  List<BetaItemBrief> _myItems = const [];

  /// 已上传成功的图片 URL（相对路径）。
  final List<String> _images = [];

  /// 正在上传的本地图片路径。
  final List<String> _uploading = [];

  static const int _maxImages = 6;
  static const int _maxImageBytes = 10 * 1024 * 1024; // 10 MB

  bool get _isEdit => widget.editItem != null;

  @override
  void initState() {
    super.initState();
    _projectId = widget.editItem?.brief.projectId ?? widget.initialProjectId;
    if (_projectId.isEmpty) _projectId = 'general';
    _revisitOf = widget.revisitOf;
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
      _loadMyItems();
    }
  }

  Future<void> _loadMyItems() async {
    if (!Session.instance.isLoggedIn) return;
    try {
      final page = await BetaApi.list(mine: true);
      if (!mounted) return;
      setState(() => _myItems = page.items.take(8).toList());
    } catch (_) {
      // 拿不到就不显示「关联原反馈」区域
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    _steps.dispose();
    _expect.dispose();
    _device.dispose();
    _contact.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openLogin() async {
    final ok = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (context) => const LoginPage()));
    if (ok == true && mounted) setState(() {});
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
      if (_isEdit) {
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
        title: Text(_isEdit ? '修改反馈' : '提交反馈'),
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
                    if (widget.projects.isNotEmpty) ...[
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
                              onSelected: (_) =>
                                  setState(() => _projectId = p.id),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (!_isEdit && _myItems.isNotEmpty) ...[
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
                            '本次提交会关联到原反馈，回访完成后原反馈可获得积分。',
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
                          for (final it in _myItems)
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
                    _field(
                      controller: _title,
                      label: '标题',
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
                    _field(
                      controller: _expect,
                      label: '期望结果（选填）',
                      hint: '你希望它应该是什么样',
                      maxLines: 2,
                      maxLength: 1000,
                    ),
                    const SizedBox(height: 12),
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
                            _BetaImageThumb(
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
                      '提交后管理员会按严重程度定级并发放积分奖励，处理进度通过系统通知推送。',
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
    int maxLines = 1,
    int? minLines,
    int? maxLength,
    String? Function(String?)? validator,
  }) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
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

class _BetaImageThumb extends StatelessWidget {
  const _BetaImageThumb({required this.url, required this.onRemove});

  final String url;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final full = url.startsWith('http')
        ? url
        : '${ApiConfig.media}$url';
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
                errorBuilder: (_, __, ___) => Container(
                  color: palette.surface,
                  child: Icon(Icons.broken_image_outlined, color: palette.text3),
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
                child: const Icon(Icons.close,
                    size: 14, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
