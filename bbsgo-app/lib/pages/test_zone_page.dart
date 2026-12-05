import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/config.dart';
import '../api/testserver_api.dart';
import '../models/testserver.dart';
import '../services/browser_launcher.dart';
import '../theme/app_theme.dart';
import '../widgets/image_viewer.dart';
import 'shop_page.dart';
import 'test_feedback_page.dart';

/// 测试专区：当前参加的测试项目 → 四个子栏（公告/悬赏征集/技术验证/问卷调研）→ 帖子。
///
/// 只有测试服构建 + 白名单用户才看得到；数据全部来自测试服独立库。
/// 传入 [pinnedProjectId] 时直接进入该项目（众测平台第三个栏），不显示项目列表。
class TestZonePage extends StatefulWidget {
  const TestZonePage({
    super.key,
    required this.me,
    required this.onOpenProject,
    this.pinnedProjectId,
  });

  final TsMe me;

  /// 点击「众测项目」按钮时跳回众测 tab，并切到对应项目。
  final ValueChanged<String> onOpenProject;

  /// 非空：固定展示该测试项目，复用封闭测试专区的反馈与子栏逻辑
  final String? pinnedProjectId;

  @override
  State<TestZonePage> createState() => _TestZonePageState();
}

class _TestZonePageState extends State<TestZonePage> {
  TsProject? _project;
  String _section = 'notice';
  List<TsPostBrief> _posts = const [];
  bool _loading = false;
  String? _error;

  List<TsFeedback> _feedbacks = const [];
  bool _fbLoading = false;
  String? _fbError;

  /// 「众测反馈」固定排在每个项目子栏的最前面。
  static const TsSection _feedbackSection =
      TsSection(key: '__feedback', name: '众测反馈', emoji: '📝');

  @override
  void initState() {
    super.initState();
    final pinned = widget.pinnedProjectId;
    if (pinned != null && pinned.isNotEmpty) {
      for (final p in widget.me.projects) {
        if (p.id == pinned) {
          _project = p;
          break;
        }
      }
      if (_project != null) {
        _section = _sections.first.key;
        WidgetsBinding.instance.addPostFrameCallback((_) => _loadFeedbacks());
      }
    }
  }

  List<TsSection> get _sections {
    final base = widget.me.sections.isEmpty
        ? const [
            TsSection(key: 'notice', name: '公告', emoji: '📢'),
            TsSection(key: 'bounty', name: '悬赏征集', emoji: '💰'),
            TsSection(key: 'tech', name: '技术验证', emoji: '🧪'),
            TsSection(key: 'survey', name: '问卷调研', emoji: '📋'),
          ]
        : widget.me.sections;
    return [_feedbackSection, ...base];
  }

  Future<void> _loadPosts() async {
    final project = _project;
    if (project == null) return;
    if (_section == _feedbackSection.key) {
      return _loadFeedbacks();
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await TestServerApi.posts(
        projectId: project.id,
        section: _section,
      );
      if (!mounted) return;
      setState(() {
        _posts = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _loadFeedbacks() async {
    final project = _project;
    if (project == null) return;
    setState(() {
      _fbLoading = true;
      _fbError = null;
    });
    try {
      final list = await TestServerApi.feedbackList(projectId: project.id);
      if (!mounted) return;
      setState(() {
        _feedbacks = list;
        _fbLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fbLoading = false;
        _fbError = '$e';
      });
    }
  }

  Future<void> _createFeedback() async {
    final project = _project;
    if (project == null) return;
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TestFeedbackPage(
          projectId: project.id,
          projectName: project.name,
        ),
      ),
    );
    if (ok == true && mounted) {
      _loadFeedbacks();
    }
  }

  void _openProject(TsProject project) {
    setState(() {
      _project = project;
      _section = _sections.first.key;
      _posts = const [];
    });
    _loadPosts();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final pinned = widget.pinnedProjectId;
    if (pinned != null && pinned.isNotEmpty && _project == null) {
      return Center(
        child: Text(
          '该测试项目已下线或暂不可见',
          style: TextStyle(color: palette.text3, fontSize: 13),
        ),
      );
    }
    return Column(
      children: [
        _header(palette),
        Expanded(
          child: _project == null ? _projectList(palette) : _postArea(palette),
        ),
      ],
    );
  }

  Widget _header(AppPalette palette) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      child: Row(
        children: [
          if (_project != null && widget.pinnedProjectId == null) ...[
            GestureDetector(
              onTap: () => setState(() {
                _project = null;
                _posts = const [];
              }),
              child: Icon(Icons.arrow_back_ios_new_rounded,
                  size: 16, color: palette.text3),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              _project?.name ?? widget.me.barText,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.text,
              ),
            ),
          ),
          if (widget.me.hotVersion.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: palette.primarySoft,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                widget.me.hotVersion,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: palette.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _projectList(AppPalette palette) {
    if (widget.me.projects.isEmpty) {
      return Center(
        child: Text(
          '还没有参加任何测试项目',
          style: TextStyle(color: palette.text3, fontSize: 13),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: widget.me.projects.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final p = widget.me.projects[index];
        return GestureDetector(
          onTap: () => _openProject(p),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(16),
              boxShadow: softShadow(Theme.of(context).brightness),
            ),
            child: Row(
              children: [
                const Text('🧪', style: TextStyle(fontSize: 22)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: palette.text,
                        ),
                      ),
                      if (p.desc.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          p.desc,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: palette.text3),
                        ),
                      ],
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: palette.text3),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _postArea(AppPalette palette) {
    return Column(
      children: [
        SizedBox(
          height: 42,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _sections.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final s = _sections[index];
              final active = s.key == _section;
              return GestureDetector(
                onTap: () {
                  if (s.key == _section) return;
                  setState(() => _section = s.key);
                  _loadPosts();
                },
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    color: active ? palette.primarySoft : palette.surface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${s.emoji} ${s.name}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? palette.primary : palette.text3,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: _section == _feedbackSection.key
              ? _feedbackArea(palette)
              : _postList(palette),
        ),
      ],
    );
  }

  Widget _feedbackArea(AppPalette palette) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '我的反馈${_feedbacks.isEmpty ? '' : '（${_feedbacks.length}）'}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.text2,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _createFeedback,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('提交反馈',
                    style: TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
        ),
        Expanded(child: _feedbackList(palette)),
      ],
    );
  }

  Widget _feedbackList(AppPalette palette) {
    if (_fbLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_fbError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_fbError!, style: TextStyle(color: palette.text3)),
            const SizedBox(height: 10),
            TextButton(onPressed: _loadFeedbacks, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_feedbacks.isEmpty) {
      return Center(
        child: Text(
          '还没有提交过反馈，点右上角提交',
          style: TextStyle(color: palette.text3, fontSize: 13),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: _feedbacks.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final f = _feedbacks[index];
        final color = f.approved
            ? palette.primary
            : (f.status == 'rejected'
                ? palette.text3
                : const Color(0xFFB78200));
        return GestureDetector(
          onTap: () => _showFeedback(f),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: palette.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _timeText(f.createTime),
                        style:
                            TextStyle(fontSize: 11.5, color: palette.text3),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _statusLabel(f),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: palette.text3),
              ],
            ),
          ),
        );
      },
    );
  }

  String _statusLabel(TsFeedback f) {
    if (f.approved) return f.points > 0 ? '已通过 +${f.points}' : '已通过';
    if (f.status == 'rejected') return '未通过';
    return '待审核';
  }

  String _timeText(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  void _showFeedback(TsFeedback f) {
    final palette = AppPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      f.title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: palette.text,
                      ),
                    ),
                  ),
                  Text(
                    _statusLabel(f),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: f.approved
                          ? palette.primary
                          : (f.status == 'rejected'
                              ? palette.text3
                              : const Color(0xFFB78200)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                f.content.isEmpty ? '（没有填写描述）' : f.content,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.6,
                  color: palette.text2,
                ),
              ),
              if (f.steps.isNotEmpty) ...[
                const SizedBox(height: 14),
                _DetailSection(title: '复现步骤', text: f.steps),
              ],
              if (f.expect.isNotEmpty) ...[
                const SizedBox(height: 14),
                _DetailSection(title: '期望结果', text: f.expect),
              ],
              if (f.device.isNotEmpty) ...[
                const SizedBox(height: 14),
                _DetailSection(title: '设备信息', text: f.device),
              ],
              if (f.images.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  '截图',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: palette.text3,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final url in f.images)
                      GestureDetector(
                        onTap: () => showImageViewer(
                          context,
                          f.images.map(ApiConfig.media).toList(),
                          initialIndex: f.images.indexOf(url),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: CachedNetworkImage(
                            imageUrl: ApiConfig.media(url),
                            width: 84,
                            height: 84,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => Container(
                              width: 84,
                              height: 84,
                              color: palette.surface2,
                            ),
                            errorWidget: (_, __, ___) => Container(
                              width: 84,
                              height: 84,
                              color: palette.surface2,
                              child: Icon(
                                Icons.broken_image_outlined,
                                size: 22,
                                color: palette.text3,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (f.reviewNote.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  '管理员备注',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: palette.text3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  f.reviewNote,
                  style: TextStyle(fontSize: 13.5, color: palette.text2),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _postList(AppPalette palette) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: TextStyle(color: palette.text3)),
            const SizedBox(height: 10),
            TextButton(onPressed: _loadPosts, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_posts.isEmpty) {
      return Center(
        child: Text(
          '这里还没有内容',
          style: TextStyle(color: palette.text3, fontSize: 13),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: _posts.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final p = _posts[index];
        return GestureDetector(
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => TestPostDetailPage(
                postId: p.id,
                onOpenProject: widget.onOpenProject,
              ),
            ),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    p.title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.text,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: palette.text3),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 测试帖详情：纯文本正文 + 最多 6 个按钮。
class TestPostDetailPage extends StatefulWidget {
  const TestPostDetailPage({
    super.key,
    required this.postId,
    this.onOpenProject,
  });

  final String postId;
  final ValueChanged<String>? onOpenProject;

  @override
  State<TestPostDetailPage> createState() => _TestPostDetailPageState();
}

class _TestPostDetailPageState extends State<TestPostDetailPage> {
  TsPost? _post;
  String? _error;
  bool _confirmed = false;
  int _confirmCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await TestServerApi.post(widget.postId);
      if (!mounted) return;
      setState(() {
        _post = p;
        _confirmed = p.confirmed;
        _confirmCount = p.confirmCount;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  Future<void> _onButton(TsButton b) async {
    switch (b.type) {
      case 'url':
        final ok = await BrowserLauncher.open(b.value);
        if (!mounted) return;
        if (!ok) {
          _toast('链接已复制，请粘贴到浏览器打开');
        }
        break;
      case 'copy':
        await Clipboard.setData(ClipboardData(text: b.value));
        if (!mounted) return;
        _toast('已复制');
        break;
      case 'post':
        if (b.value.isEmpty) return;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => TestPostDetailPage(
              postId: b.value,
              onOpenProject: widget.onOpenProject,
            ),
          ),
        );
        break;
      case 'project':
        if (b.value.isEmpty) return;
        Navigator.of(context).popUntil((route) => route.isFirst);
        widget.onOpenProject?.call(b.value);
        break;
      case 'shop':
        await Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const ShopPage()),
        );
        break;
      case 'survey':
        if (b.value.startsWith('http')) {
          await BrowserLauncher.open(b.value);
        } else if (b.value.isNotEmpty) {
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => TestPostDetailPage(
                postId: b.value,
                onOpenProject: widget.onOpenProject,
              ),
            ),
          );
        } else {
          _toast('问卷暂未开放');
        }
        break;
      case 'confirm':
        if (_confirmed) return;
        try {
          final count = await TestServerApi.confirmPost(widget.postId);
          if (!mounted) return;
          setState(() {
            _confirmed = true;
            _confirmCount = count;
          });
          _toast('已确认');
        } catch (e) {
          if (!mounted) return;
          _toast('$e');
        }
        break;
      default:
        _toast('暂不支持这个按钮');
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.bg,
      appBar: AppBar(
        title: const Text('详情'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
        ),
      ),
      body: SafeArea(
        top: false,
        child: _post == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Text(_error!, style: TextStyle(color: palette.text3)),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
                children: [
                  Text(
                    _post!.title,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: palette.text,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _post!.content,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.7,
                      color: palette.text2,
                    ),
                  ),
                  if (_post!.buttons.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    if (_confirmCount > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          '已确认 $_confirmCount 人',
                          style: TextStyle(fontSize: 12.5, color: palette.text2),
                        ),
                      ),
                    ..._post!.buttons.map(
                      (b) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: b.type == 'confirm' && _confirmed
                                ? null
                                : () => _onButton(b),
                            child: Text(
                              b.type == 'confirm' && _confirmed ? '已确认' : b.label,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

/// 反馈详情弹层里的小节：标签 + 正文。
class _DetailSection extends StatelessWidget {
  const _DetailSection({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: palette.text3,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          text,
          style: TextStyle(fontSize: 13.5, height: 1.55, color: palette.text2),
        ),
      ],
    );
  }
}
