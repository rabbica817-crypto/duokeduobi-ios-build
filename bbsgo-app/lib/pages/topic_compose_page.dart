import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  /// 草稿 key 前缀：新帖和「编辑某帖」分开存，互不覆盖。
  static const String _newDraftKey = 'topic.draft.new';

  /// 新帖固定一个 key；编辑时带上 topicId，确保不会串用别的帖子草稿。
  String get _draftKey => widget.editing == null
      ? _newDraftKey
      : 'topic.draft.edit.${widget.editing!.id}';

  /// 自动保存草稿的防抖计时器：停止输入约 500ms 后落盘。
  Timer? _draftTimer;

  /// 已确认离开（或发布成功），此后不再写草稿。
  bool _leaving = false;

  /// 离开确认弹窗是否正在显示，避免重复弹。
  bool _askingLeave = false;

  /// 当前页面所在的 ModalRoute，用来临时挂 LocalHistoryEntry。
  ModalRoute<dynamic>? _route;

  /// 拦截系统返回时垫在路由上的 entry，见 [_holdPopShield]。
  LocalHistoryEntry? _popShield;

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
    // 标题 / 正文 / 标签变化后防抖落草稿（分类在选中的地方单独触发）
    _title.addListener(_scheduleDraftSave);
    _content.addListener(_scheduleDraftSave);
    _tags.addListener(_scheduleDraftSave);
    _loadCategories();
    // 首帧后再查草稿，避免在 build 期间弹窗
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeRestoreDraft());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 系统返回时要往路由上挂 LocalHistoryEntry，这里缓存一下
    _route = ModalRoute.of<dynamic>(context);
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _draftTimer = null;
    // 兜底：如果没走「保留草稿」的确认流程就被外部 pop 掉（例如
    // AppScaffold 在 Android < 15 上抢先关页面），也把当前内容留一份。
    if (!_leaving) {
      // _buildDraft 是同步的，在控制器 dispose 之前取好快照
      final draft = _buildDraft();
      if (draft != null) unawaited(_saveDraft(draft));
    }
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

  // ─────────────────────────── 草稿 ───────────────────────────

  /// 输入变化：500ms 内的连续输入只落一次盘。
  void _scheduleDraftSave() {
    if (_leaving) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 500), () {
      _draftTimer = null;
      unawaited(_persistDraft());
    });
  }

  /// 当前内容是否有必要存草稿 / 拦返回。
  ///
  /// 新帖：标题、正文、标签任意一个非空。
  /// 编辑：和原帖比有改动（只是打开看一眼退出，不算未完成内容）。
  bool get _hasDraftableContent {
    final title = _title.text.trim();
    final content = _content.text.trim();
    final tags = _tags.text.trim();
    final editing = widget.editing;
    if (editing == null) {
      return title.isNotEmpty || content.isNotEmpty || tags.isNotEmpty;
    }
    final originCategory = editing.category?.id ?? widget.preselectedCategoryId;
    return title != editing.title.trim() ||
        content != editing.content.trim() ||
        tags != editing.tags.join(' ').trim() ||
        _categoryId != originCategory;
  }

  /// 同步生成草稿快照；没有可保存内容时返回 null。
  _TopicDraft? _buildDraft() {
    if (!_hasDraftableContent) return null;
    return _TopicDraft(
      title: _title.text,
      content: _content.text,
      tags: _tags.text,
      categoryId: _categoryId,
      savedAt: DateTime.now(),
      topicId: widget.editing?.id,
    );
  }

  /// 写入草稿；内容为空时顺手清掉旧草稿。
  Future<void> _persistDraft() async {
    if (_leaving) return;
    final draft = _buildDraft();
    final prefs = await SharedPreferences.getInstance();
    // 取实例期间可能已经发布 / 退出，别再把草稿写回去
    if (_leaving) return;
    if (draft == null) {
      await prefs.remove(_draftKey);
    } else {
      await prefs.setString(_draftKey, jsonEncode(draft.toJson()));
    }
  }

  Future<void> _saveDraft(_TopicDraft draft) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_draftKey, jsonEncode(draft.toJson()));
  }

  Future<void> _clearDraft() async {
    _draftTimer?.cancel();
    _draftTimer = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_draftKey);
  }

  /// 进页面时检查草稿：存在且内容非空就问「恢复还是丢弃」。
  Future<void> _maybeRestoreDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_draftKey);
    if (raw == null) return;
    final draft = _TopicDraft.decode(raw);
    // 草稿必须属于当前目标（新帖 / 这篇帖子），解析失败或串了就清掉
    if (draft == null || draft.isEmpty || draft.topicId != widget.editing?.id) {
      await prefs.remove(_draftKey);
      return;
    }
    if (!mounted) return;
    final restore = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('发现未完成的草稿'),
        content: Text('上次编辑于 ${_formatDraftTime(draft.savedAt)}，是否恢复？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('丢弃'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('恢复草稿'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (restore == true) {
      setState(() {
        _title.text = draft.title;
        _content.text = draft.content;
        _tags.text = draft.tags;
        final categoryId = draft.categoryId;
        if (categoryId != null && categoryId.isNotEmpty) {
          // 分区列表还没回来时先按草稿填，回来后 _loadCategories 会校验
          final usable =
              _categories.isEmpty ||
              (_categories.any((c) => c.id == categoryId) &&
                  !_lockedCategoryIds.contains(categoryId));
          if (usable) _categoryId = categoryId;
        }
      });
    } else if (restore == false) {
      await _clearDraft();
    }
    // restore == null（点空白 / 返回键）：草稿保留，等用户下次再决定
  }

  String _formatDraftTime(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.month}月${time.day}日 ${two(time.hour)}:${two(time.minute)}';
  }

  // ───────────────────────── 离开保护 ─────────────────────────

  /// 系统返回：PopScope 先拦下，先垫防强制 pop 的 entry，再弹确认框。
  void _onPopInvoked(bool didPop, Object? result) {
    if (didPop) return;
    _holdPopShield();
    // 放到微任务里：先让外层 AppScaffold 那次强制 pop 走完，再 push 弹窗
    Future<void>.microtask(() {
      if (mounted) _handleLeaveRequest();
    });
  }

  /// 在路由上垫一个 LocalHistoryEntry。
  ///
  /// AppScaffold 在 Android < 15 上会给每页再包一层 PopScope，系统返回时
  /// 它直接 `Navigator.pop()`，会抢在我们的确认框之前把页面关掉（外层拦不住）。
  /// 垫上这层 entry 后，那次 pop 只会消耗 entry、页面留下，决定权回到这里。
  void _holdPopShield() {
    final route = _route;
    if (route == null || _popShield != null) return;
    late final LocalHistoryEntry entry;
    entry = LocalHistoryEntry(
      onRemove: () {
        if (_popShield == entry) _popShield = null;
      },
    );
    _popShield = entry;
    route.addLocalHistoryEntry(entry);
  }

  void _releasePopShield() {
    final entry = _popShield;
    if (entry == null) return;
    _popShield = null;
    _route?.removeLocalHistoryEntry(entry);
  }

  /// 关闭按钮 / 系统返回共用：有内容先确认，没内容直接退出。
  Future<void> _handleLeaveRequest() async {
    if (!mounted || _leaving || _askingLeave) return;
    if (!_hasDraftableContent) {
      _popPage();
      return;
    }
    _askingLeave = true;
    final choice = await showDialog<_LeaveChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('内容还没发布'),
        content: const Text('退出后可以恢复这篇内容，也可以直接丢弃。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _LeaveChoice.stay),
            child: const Text('继续编辑'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, _LeaveChoice.keepDraft),
            child: const Text('保留草稿并退出'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, _LeaveChoice.discard),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('丢弃并退出'),
          ),
        ],
      ),
    );
    _askingLeave = false;
    if (!mounted) return;
    switch (choice) {
      case _LeaveChoice.keepDraft:
        await _persistDraft();
        if (!mounted) return;
        _popPage();
      case _LeaveChoice.discard:
        await _clearDraft();
        if (!mounted) return;
        _popPage();
      case _LeaveChoice.stay:
      case null:
        // 继续编辑：把垫片撤掉，恢复成正常页面
        _releasePopShield();
    }
  }

  /// 退出页面：标记 _leaving，撤掉垫片，再按原逻辑 pop。
  void _popPage([Object? result]) {
    if (!mounted) return;
    _leaving = true;
    _draftTimer?.cancel();
    _draftTimer = null;
    _releasePopShield();
    Navigator.of(context).pop(result);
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
      // 发布成功：草稿没有保留价值了，清掉再退出。
      // 本地存储失败不该影响「已经发布成功」这个结果，所以单独兜住。
      try {
        await _clearDraft();
      } catch (_) {}
      if (!mounted) return;
      _popPage(true);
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

    final page = AppScaffold(
      appBar: AppBar(
        title: Text(widget.editing == null ? '发帖' : '编辑帖子'),
        leading: IconButton(
          onPressed: _handleLeaveRequest,
          icon: const Icon(Icons.close_rounded, size: 22),
          tooltip: '关闭',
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
                      onChanged: (value) {
                        setState(() => _categoryId = value);
                        // 分区也是草稿的一部分
                        _scheduleDraftSave();
                      },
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

    // 拦系统返回：canPop 恒为 false，是否真的离开交给确认弹窗决定。
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: _onPopInvoked,
      child: page,
    );
  }
}

/// 离开时的三个选择。
enum _LeaveChoice { keepDraft, stay, discard }

/// 本地草稿快照：只存能恢复的输入字段，不碰发布请求。
class _TopicDraft {
  const _TopicDraft({
    required this.title,
    required this.content,
    required this.tags,
    required this.categoryId,
    required this.savedAt,
    required this.topicId,
  });

  final String title;
  final String content;
  final String tags;
  final String? categoryId;
  final DateTime savedAt;

  /// null 表示新帖；非空表示编辑该 topicId 的帖子。
  final String? topicId;

  /// 只选过分区之类的空草稿，不值得提示恢复。
  bool get isEmpty =>
      title.trim().isEmpty && content.trim().isEmpty && tags.trim().isEmpty;

  Map<String, Object?> toJson() => {
        'title': title,
        'content': content,
        'tags': tags,
        'categoryId': categoryId,
        'savedAt': savedAt.millisecondsSinceEpoch,
        'topicId': topicId,
      };

  static _TopicDraft? decode(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return null;
      final topicId = data['topicId'];
      final savedAt = data['savedAt'];
      return _TopicDraft(
        title: data['title'] is String ? data['title'] as String : '',
        content: data['content'] is String ? data['content'] as String : '',
        tags: data['tags'] is String ? data['tags'] as String : '',
        categoryId:
            data['categoryId'] is String ? data['categoryId'] as String : null,
        savedAt: DateTime.fromMillisecondsSinceEpoch(
          savedAt is num ? savedAt.toInt() : 0,
        ),
        topicId: topicId is String ? topicId : null,
      );
    } catch (_) {
      return null;
    }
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
