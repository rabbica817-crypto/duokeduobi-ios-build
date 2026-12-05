import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../models/category.dart';
import '../models/topic.dart';
import '../services/image_picker.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/state_views.dart';
import 'login_page.dart';

/// 发帖页：标题 + 分类 + 正文（markdown）+ 标签。
///
/// 提交走 bbs-go 的 POST /api/topic/create，与网页版共用同一套字段，
/// 帖子会原样出现在论坛列表里。图片在补丁里暂不支持（原生图片选择器加不进补丁）。
class TopicComposePage extends StatefulWidget {
  const TopicComposePage({super.key, this.preselectedCategoryId, this.editing});

  /// 从分区页点进来时预选的分区。
  final String? preselectedCategoryId;

  /// 非空表示编辑既有帖子，提交走 /api/topic/edit/{id}。
  final Topic? editing;

  @override
  State<TopicComposePage> createState() => _TopicComposePageState();
}

class _TopicComposePageState extends State<TopicComposePage> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _content = TextEditingController();
  final _tags = TextEditingController();

  List<Category> _categories = const [];
  String? _categoryId;
  bool _loadingCategories = true;
  bool _submitting = false;

  /// 已上传成功的图片 URL（相对路径，展示时用 ApiConfig.media 拼域名）。
  final List<String> _images = [];

  /// 正在上传的本地图片路径，用来显示占位和禁用按钮。
  final List<String> _uploading = [];

  /// 单张上限 10MB，和 bbs-go 的 UploadMaxBytes 对齐。
  static const int _maxImageBytes = 10 * 1024 * 1024;

  /// 最多 9 张，和网页端一致。
  static const int _maxImages = 9;

  /// 站长 / 管理员才能发公告，普通用户只能看。
  bool get _isAdmin => Session.instance.user?.isStaff ?? false;

  /// 当前用户不能选的分区（公告）。
  Set<String> get _lockedCategoryIds => _isAdmin
      ? const <String>{}
      : _categories
          .where((c) => c.isAnnouncement)
          .map((c) => c.id)
          .toSet();

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    _categoryId = editing?.category?.id ?? widget.preselectedCategoryId;
    if (editing != null) {
      _title.text = editing.title;
      _content.text = editing.content;
      _tags.text = editing.tags.join(' ');
      _images.addAll(editing.imageList.map((e) => e.url));
    }
    _loadCategories();
  }

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    _tags.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final list = await ForumApi.categories();
      if (!mounted) return;
      // 普通帖子（type=0）只能发到非问答分区，与网页端 categoryTypeMatches(0) 一致；
      // 编辑时保留原分区（可能是网页端发的问答帖），因此不做过滤、也不自动改选。
      final normal = list.where((c) => !c.isQa).toList();
      final visible = widget.editing != null ? list : normal;
      setState(() {
        _categories = visible;
        _loadingCategories = false;
        if (widget.editing == null) {
          final locked = _isAdmin
              ? const <String>{}
              : visible
                  .where((c) => c.isAnnouncement)
                  .map((c) => c.id)
                  .toSet();
          final current = _categoryId;
          final invalid = current == null ||
              !visible.any((c) => c.id == current) ||
              locked.contains(current);
          if (invalid) {
            // 默认落在普通分区（优先「闲聊」），避免用户误发到公告区。
            final plain = visible.where((c) => !c.isAnnouncement).toList();
            final preferred = plain.where((c) => c.name.contains('闲聊'));
            _categoryId = preferred.isNotEmpty
                ? preferred.first.id
                : (plain.isNotEmpty
                    ? plain.first.id
                    : (visible.isEmpty ? null : visible.first.id));
          }
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _categories = const [];
        _loadingCategories = false;
      });
    }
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

  /// 选图并上传。上传成功才进 _images，失败只提示不阻塞。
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

  String get maxImagesLabel => '$_maxImages';

  /// 图片区：已上传的缩略图 + 上传中的占位 + 「添加图片」按钮。
  Widget _buildImageSection(AppPalette palette) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.surface2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.broken_image_outlined,
                size: 16,
                color: palette.text3,
              ),
              const SizedBox(width: 6),
              Text(
                '图片 ${_images.length}/$_maxImages',
                style: TextStyle(fontSize: 12.5, color: palette.text3),
              ),
              const Spacer(),
              Text(
                '单张不超过 10MB',
                style: TextStyle(fontSize: 11.5, color: palette.text3),
              ),
            ],
          ),
          if (_images.isNotEmpty || _uploading.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final url in _images)
                  _ImageThumb(
                    url: url,
                    onRemove: () => setState(() => _images.remove(url)),
                  ),
                // 每个上传中的图片渲染一个占位块（_uploading 里存的是本地路径，
                // 这里只关心「有几个还在传」，所以用索引做 key）
                for (var i = 0; i < _uploading.length; i++)
                  const _UploadingThumb(),
              ],
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed:
                (_images.length + _uploading.length) >= _maxImages
                    ? null
                    : _pickImage,
            icon: const Icon(Icons.broken_image_outlined, size: 17),
            label: const Text('添加图片'),
          ),
        ],
      ),
    );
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
    final categoryId = _categoryId;
    if (categoryId == null || categoryId.isEmpty) {
      _toast('请选择分区');
      return;
    }
    if (_lockedCategoryIds.contains(categoryId)) {
      _toast('仅管理员可发布公告');
      return;
    }

    // 反馈 bug 板块禁止发帖——引导去众测平台（编辑既有帖子不拦）
    if (widget.editing == null) {
      final catName =
          _categories.firstWhere((c) => c.id == categoryId, orElse: () => const Category(id: '', name: '', type: '', description: '', logo: '')).name;
      if (catName.contains(RegExp(r'bug|反馈|问题', caseSensitive: false))) {
        _toast('请前往"我的 → 众测平台"反馈 bug');
        return;
      }
    }

    setState(() => _submitting = true);
    try {
      final tags = _tags.text
          .split(RegExp(r'[,，\s]+'))
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      final editing = widget.editing;
      if (editing != null) {
        await ForumApi.editTopic(
          id: editing.id,
          title: _title.text.trim(),
          content: _content.text.trim(),
          categoryId: categoryId,
          tags: tags,
          imageList: _images,
        );
      } else {
        await ForumApi.createTopic(
          title: _title.text.trim(),
          content: _content.text.trim(),
          categoryId: categoryId,
          tags: tags,
          imageList: _images,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('发布失败，请稍后重试');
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
        title: Text(widget.editing == null ? '发帖' : '编辑帖子'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close_rounded, size: 22),
          tooltip: '取消',
        ),
        actions: [
          TextButton(
            onPressed: _submitting ? null : _submit,
            child: Text(_submitting
                ? (widget.editing == null ? '发布中…' : '保存中…')
                : (widget.editing == null ? '发布' : '保存')),
          ),
          const SizedBox(width: 6),
        ],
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
                        '登录后才能发帖',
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
                    TextFormField(
                      controller: _title,
                      maxLines: 1,
                      maxLength: 120,
                      style: TextStyle(fontSize: 15.5, color: palette.text),
                      decoration: const InputDecoration(
                        hintText: '标题',
                        counterText: '',
                      ),
                      validator: (value) {
                        final text = (value ?? '').trim();
                        if (text.isEmpty) return '标题不能为空';
                        if (text.length < 2) return '标题太短';
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    _CategoryPicker(
                      categories: _categories,
                      selected: _categoryId,
                      loading: _loadingCategories,
                      lockedIds: _lockedCategoryIds,
                      onLockedTap: () => _toast('仅管理员可发布公告'),
                      onChanged: (value) => setState(() => _categoryId = value),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _content,
                      maxLines: 10,
                      minLines: 8,
                      maxLength: 20000,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.5,
                        color: palette.text,
                      ),
                      decoration: const InputDecoration(
                        hintText: '正文（支持 Markdown 语法）',
                        alignLabelWithHint: true,
                      ),
                      validator: (value) {
                        if ((value ?? '').trim().isEmpty) {
                          return '正文不能为空';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    _buildImageSection(palette),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _tags,
                      maxLines: 1,
                      style: TextStyle(fontSize: 14, color: palette.text),
                      decoration: const InputDecoration(
                        hintText: '标签（选填，逗号分隔）',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '发布后帖子会直接进入论坛列表。内容请遵守社区规范。',
                      style: TextStyle(fontSize: 12, color: palette.text3),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: Text(_submitting ? '发布中…' : '发布帖子'),
                    ),
                    SizedBox(height: bottomSafeInset(context)),
                  ],
                ),
              ),
      ),
    );
  }
}

class _CategoryPicker extends StatelessWidget {
  const _CategoryPicker({
    required this.categories,
    required this.selected,
    required this.loading,
    required this.onChanged,
    this.lockedIds = const {},
    this.onLockedTap,
  });

  final List<Category> categories;
  final String? selected;
  final bool loading;
  final ValueChanged<String?> onChanged;

  /// 置灰不可选的分区（公告）。
  final Set<String> lockedIds;
  final VoidCallback? onLockedTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LoadingRow(text: '加载分区'),
      );
    }
    if (categories.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.surface2,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          '暂无可用分区',
          style: TextStyle(fontSize: 13, color: palette.text3),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '分区',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: palette.text2,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in categories)
              _CategoryChip(
                label: c.name,
                selected: selected == c.id,
                locked: lockedIds.contains(c.id),
                onLockedTap: onLockedTap,
                onTap: () => onChanged(c.id),
              ),
          ],
        ),
      ],
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.locked = false,
    this.onLockedTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// 置灰不可选（普通用户看公告分区）。
  final bool locked;
  final VoidCallback? onLockedTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final active = selected && !locked;
    return Material(
      color: active ? palette.primary : palette.surface2,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: locked ? onLockedTap : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? Colors.transparent : palette.line,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              color: active
                  ? Colors.white
                  : (locked ? palette.text3 : palette.text2),
            ),
          ),
        ),
      ),
    );
  }
}

/// 已上传图片的缩略图，右上角带删除。
class _ImageThumb extends StatelessWidget {
  const _ImageThumb({required this.url, required this.onRemove});

  final String url;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: CachedNetworkImage(
            imageUrl: ApiConfig.media(url),
            width: 74,
            height: 74,
            fit: BoxFit.cover,
            placeholder: (context, _) => Container(
              width: 74,
              height: 74,
              color: palette.surface,
            ),
            errorWidget: (context, _, _) => Container(
              width: 74,
              height: 74,
              color: palette.surface,
              child: Icon(
                Icons.broken_image_outlined,
                size: 20,
                color: palette.text3,
              ),
            ),
          ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: GestureDetector(
            onTap: onRemove,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: palette.text,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.close_rounded,
                size: 13,
                color: palette.surface,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 上传中的占位块。
class _UploadingThumb extends StatelessWidget {
  const _UploadingThumb();

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      width: 74,
      height: 74,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: palette.primary,
          ),
        ),
      ),
    );
  }
}
