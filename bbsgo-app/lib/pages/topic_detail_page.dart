import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:math' as math;

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../api/report_api.dart';
import '../models/comment.dart';
import '../models/topic.dart';
import '../services/image_picker.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/app_scaffold.dart';
import '../state/badge_cache.dart';
import '../widgets/avatar.dart';
import '../widgets/user_badge.dart';
import 'user_profile_page.dart';
import '../widgets/rich_content.dart';
import '../widgets/topic_image_grid.dart';
import '../widgets/image_viewer.dart';
import 'login_page.dart';
import 'topic_compose_page.dart';

class TopicDetailPage extends StatefulWidget {
  const TopicDetailPage({super.key, required this.topicId});

  final String topicId;

  @override
  State<TopicDetailPage> createState() => _TopicDetailPageState();
}

class _TopicDetailPageState extends State<TopicDetailPage> {
  Topic? _topic;

  /// 前端分组后的一级评论（replies 里挂楼中楼）。
  List<Comment> _comments = const [];

  /// 全量原始评论（未分组，用于翻页和分组）。
  List<Comment> _flatComments = const [];

  bool _loading = true;
  bool _commentsLoading = true;
  bool _commentsHasMore = true;
  final ScrollController _scrollCtrl = ScrollController();
  String? _error;

  /// 点赞状态（帖子总赞数由 bbs-go 返回，头条统计另有一份）。
  bool _liked = false;
  int _likeCount = 0;

  /// 这篇帖子当前是否在头条榜上。
  bool _onHeadline = false;

  /// 浏览上报每次打开页面只做一次。
  bool _viewReported = false;

  /// 回复上下文：正在回复哪条评论。
  /// 非 null 时输入框上方显示 "回复 @xxx · 取消"，提交时带 quoteId。
  int? _quoteId;
  String? _quoteNickname;

  /// 评论输入框。
  final _commentController = TextEditingController();
  final _commentFocus = FocusNode();
  bool _sending = false;

  /// 评论已上传的图片 URL（相对路径）。
  final List<String> _commentImages = [];

  /// 正在上传的图片数量（只用于显示占位，不需要路径）。
  int _uploadingImages = 0;

  /// 评论图片上限，和网页端一致。
  static const int _maxCommentImages = 9;

  /// 单条评论最多 500 字（输入框限制 + 提交前兜底截断）。
  static const int _maxCommentLength = 500;

  /// 单张上限 10MB，和 bbs-go 的 UploadMaxBytes 对齐。
  static const int _maxImageBytes = 10 * 1024 * 1024;

  /// 举报理由候选（单选）。
  static const List<String> _reportReasons = [
    '广告推广',
    '色情低俗',
    '辱骂攻击',
    '违法违规',
    '其他',
  ];

  /// 生日彩蛋：作者是 JK* 且当天 11/27 → 🎂 下落。
  bool get _shouldShowBirthday {
    final t = _topic;
    if (t == null) return false;
    final u = t.user;
    if (u == null) return false;
    final now = DateTime.now();
    return now.month == 11 && now.day == 27 && u.id == 'JKiEZVYABg6';
  }

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _loadAll();
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _commentController.dispose();
    _commentFocus.dispose();
    super.dispose();
  }

  void _onScroll() {}

  Future<void> _loadAll() async {
    await Future.wait([_loadTopic(), _loadComments()]);
  }

  Future<void> _loadTopic() async {
    try {
      final t = await ForumApi.topic(widget.topicId);
      if (!mounted) return;
      setState(() {
        _topic = t;
        _liked = t.liked;
        _likeCount = t.likeCount;
        _loading = false;
      });
      _reportViewOnce();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  /// 头条统计：打开详情页算一次浏览（服务端按账号 / IP+UA 五分钟去重）。
  /// 失败一律静默，不能因为统计接口挂了影响看帖。
  void _reportViewOnce() {
    if (_viewReported) return;
    _viewReported = true;
    HeadlineApi.view(widget.topicId).then((stat) {
      if (!mounted) return;
      setState(() => _onHeadline = stat.onBoard);
    }).catchError((_) {});
  }

  /// 点赞 / 取消点赞。
  ///
  /// 真正改总赞数的是 bbs-go 的 like 接口，同时把「谁第一次赞的」同步给
  /// 头条模块（那边取消不扣减、再赞不重复计数）。
  Future<void> _toggleLike() async {
    final t = _topic;
    if (t == null) return;
    if (!await _ensureLoggedIn() || !mounted) return;
    final next = !_liked;
    try {
      await ForumApi.setTopicLike(t.id, next);
      try {
        await HeadlineApi.like(t.id, like: next);
      } catch (_) {
        // 头条统计失败不影响点赞本身
      }
      if (!mounted) return;
      setState(() {
        _liked = next;
        _likeCount = math.max(0, _likeCount + (next ? 1 : -1));
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : '操作失败')),
      );
    }
  }

  /// 全量拉取 + 分组：bbs-go 这个部署不嵌套 replies，
  /// 所有评论（包括楼中楼）平铺返回，靠 quoteId 区分层级。
  Future<void> _loadComments() async {
    try {
      final all = <Comment>[];
      var cursor = '';
      var hasMore = true;
      while (hasMore) {
        final result = await ForumApi.comments(widget.topicId, cursor: cursor);
        all.addAll(result.items);
        cursor = result.cursor;
        hasMore = result.hasMore && cursor.isNotEmpty;
      }
      final grouped = _groupComments(all);
      if (!mounted) return;
      setState(() {
        _flatComments = all;
        _comments = grouped;
        _commentsHasMore = false; // 全量拉完了
        _commentsLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _commentsLoading = false;
      });
    }
  }

  /// 把平铺的 comments 按 quoteId 分组：quoteId==0 为一级，其余挂到对应 parent.replies。
  List<Comment> _groupComments(List<Comment> flat) {
    final byId = <int, Comment>{};
    for (final c in flat) {
      byId[c.id] = c;
    }

    /// 回复可能回复的是楼中楼（quoteId 指向二级评论）。
    /// 往上找到它最终所属的一级评论，否则会挂在一个不存在的一级节点上而消失。
    int rootIdOf(Comment c) {
      var cur = c;
      var depth = 0;
      while (cur.quoteId > 0 && depth < 50) {
        final parent = byId[cur.quoteId];
        // 被回复的评论已删除：保持原行为，不强行挪到别的楼
        if (parent == null) return cur.quoteId;
        if (parent.quoteId == 0) return parent.id;
        cur = parent;
        depth++;
      }
      return cur.id;
    }

    final children = <int, List<Comment>>{};
    for (final c in flat) {
      if (c.isReply) {
        children.putIfAbsent(rootIdOf(c), () => []).add(c);
      }
    }
    final roots = <Comment>[];
    for (final c in flat) {
      if (c.isReply) continue;
      final kids = children[c.id] ?? const [];
      roots.add(Comment(
        id: c.id,
        content: c.content,
        createTime: c.createTime,
        user: c.user,
        likeCount: c.likeCount,
        replies: kids,
        imageList: c.imageList,
      ));
    }
    return roots;
  }

  Future<void> _submitComment() async {
    var text = _commentController.text.trim();
    if (text.isEmpty && _commentImages.isEmpty) return;
    if (_sending) return;

    // 粘贴超长文本时兜底截断：输入框的 maxLength 一般会拦住，
    // 但非正常输入法 / 旧版本补丁可能绕过，这里再兜一层。
    if (text.length > _maxCommentLength) {
      text = text.substring(0, _maxCommentLength);
      _commentController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(content: Text('评论最多 500 字，已截断')),
        );
    }

    setState(() => _sending = true);
    final quoteId = _quoteId;
    try {
      await ForumApi.createComment(
        topicId: widget.topicId,
        content: text,
        quoteId: quoteId ?? 0,
        imageList: List.from(_commentImages),
      );
      if (!mounted) return;
      _commentController.clear();
      setState(() {
        _commentImages.clear();
        _quoteId = null;
        _quoteNickname = null;
        _sending = false;
      });
      await _loadComments();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('评论成功')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('评论失败，请重试')),
      );
    }
  }

  Future<void> _pickAndUploadCommentImage() async {
    if (_commentImages.length + _uploadingImages >= _maxCommentImages) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('最多 $_maxCommentImages 张图片')),
      );
      return;
    }
    final path = await ImagePickerService.pick();
    if (path == null) return;
    if ((await ImagePickerService.sizeOf(path)) > _maxImageBytes) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('图片超过 10MB')));
      return;
    }
    setState(() => _uploadingImages++);
    try {
      final url = await ForumApi.uploadImage(path);
      if (!mounted) return;
      if (url == null) {
        setState(() => _uploadingImages--);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('图片上传失败')),
        );
        return;
      }
      setState(() {
        _commentImages.add(url);
        _uploadingImages--;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingImages--);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('图片上传失败')),
      );
    }
  }

  bool _canDeleteComment(Comment c) {
    final me = Session.instance.user;
    if (me == null) return false;
    if (me.id == c.user?.id) return true;
    return me.roles.any((r) => r == 'owner' || r == 'administrator');
  }

  /// 未登录时跳登录页，登录成功回到本页（push 登录页，不重建帖子页）。
  Future<bool> _ensureLoggedIn() async {
    if (Session.instance.isLoggedIn) return true;
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const LoginPage()),
    );
    if (!mounted) return false;
    if (ok == true) setState(() {});
    return Session.instance.isLoggedIn;
  }

  /// 点评论输入框：游客直接去登录，登录成功回到本页并聚焦输入框。
  Future<void> _onCommentInputTap() async {
    if (Session.instance.isLoggedIn) return;
    final ok = await _ensureLoggedIn();
    if (!ok || !mounted) return;
    _commentFocus.requestFocus();
  }

  /// 进入回复状态。
  ///
  /// [c] 是用户实际点的那条评论（楼中楼里就是那条子评论），quoteId 用它。
  /// [fallbackNickname] 是所在楼的一级评论作者昵称：子评论的 user 为空时
  /// 用它兜底，避免显示成当前登录用户。
  ///
  /// 不再往输入框预填 `@昵称 `：那样容易造成「@ 指向自己」和内容重复，
  /// 现在只在输入框上方显示「回复 @昵称」提示条，提交时只带 quoteId。
  Future<void> _startReply(Comment c, [String fallbackNickname = '']) async {
    // 游客点「回复」同样直接跳登录，登录后继续进入回复状态
    if (!await _ensureLoggedIn() || !mounted) return;
    final meNickname = Session.instance.user?.nickname.trim() ?? '';
    var nickname = c.user?.nickname.trim() ?? '';
    if (nickname.isEmpty) {
      nickname = fallbackNickname.trim();
      // 兜底昵称也不能是当前登录用户（可能是自己发的楼，子评论作者缺失）。
      if (nickname.isEmpty || nickname == meNickname) nickname = '楼主';
    }
    setState(() {
      _quoteId = c.id;
      _quoteNickname = nickname;
    });
    _commentFocus.requestFocus();
  }

  void _cancelReply() {
    setState(() {
      _quoteId = null;
      _quoteNickname = null;
    });
  }

  Future<void> _deleteComment(Comment c, int index) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除评论'),
        content: const Text('确定要删除这条评论吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ForumApi.deleteComment(c.id);
      if (!mounted) return;
      // 从 flat 列表移除 + 重新分组（一级/楼中楼都能正确删）
      setState(() {
        _flatComments.removeWhere((x) => x.id == c.id);
        _comments = _groupComments(_flatComments);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已删除')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('删除失败')),
      );
    }
  }

  bool get _isStaff {
    final me = Session.instance.user;
    if (me == null) return false;
    return me.isStaff ||
        me.roles.any((r) => r == 'owner' || r == 'administrator');
  }

  bool get _isMyTopic {
    final me = Session.instance.user;
    final t = _topic;
    if (me == null || t == null) return false;
    return t.user?.id == me.id;
  }

  Future<void> _openEdit() async {
    final t = _topic;
    if (t == null) return;
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => TopicComposePage(editing: t)),
    );
    if (ok == true && mounted) await _loadTopic();
  }

  Future<void> _deleteTopic() async {
    final t = _topic;
    if (t == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除帖子'),
        content: const Text('删除后无法恢复，确定吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ForumApi.deleteTopic(t.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('删除失败')));
    }
  }

  Future<void> _toggleSticky() async {
    final t = _topic;
    if (t == null) return;
    try {
      await ForumApi.setTopicSticky(t.id, !t.sticky);
      if (!mounted) return;
      await _loadTopic();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.sticky ? '已取消置顶' : '已置顶')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('操作失败')));
    }
  }

  Future<void> _toggleRecommend() async {
    final t = _topic;
    if (t == null) return;
    try {
      await ForumApi.setTopicRecommend(t.id, !t.recommend);
      if (!mounted) return;
      await _loadTopic();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.recommend ? '已取消推荐' : '已推荐')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('操作失败')));
    }
  }

  /// 复制帖子链接。
  ///
  /// 指向 bbs-go 网页版的帖子页（`webBase/topic/<编码id>`），
  /// 浏览器打开即可查看，不能复用只代理 /api 的 [ApiConfig.forumBase]。
  Future<void> _copyTopicLink() async {
    final id = _topic?.id ?? widget.topicId;
    final url = '${ApiConfig.webBase}/topic/${Uri.encodeComponent(id)}';
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('链接已复制')),
    );
  }

  /// 举报弹窗：单选理由 + 选填补充说明（最多 200 字）。
  Future<void> _openReport() async {
    final t = _topic;
    if (t == null) return;
    final controller = TextEditingController();
    var reason = _reportReasons.first;
    final result = await showDialog<({String reason, String detail})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final palette = AppPalette.of(dialogContext);
          return AlertDialog(
            title: const Text('举报帖子'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in _reportReasons)
                    InkWell(
                      onTap: () => setDialogState(() => reason = item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            // 自绘单选圆点，避免引入新的图标资源
                            Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  width: 1.5,
                                  color: reason == item
                                      ? palette.primary
                                      : palette.line,
                                ),
                              ),
                              child: reason == item
                                  ? Center(
                                      child: Container(
                                        width: 9,
                                        height: 9,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: palette.primary,
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 10),
                            Text(item),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: controller,
                    maxLength: 200,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: '补充说明（选填）',
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  dialogContext,
                  (reason: reason, detail: controller.text.trim()),
                ),
                child: const Text('提交举报'),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (result == null || !mounted) return;
    await _submitReport(t, result.reason, result.detail);
  }

  Future<void> _submitReport(Topic t, String reason, String detail) async {
    try {
      await ReportApi.submit(
        targetType: 'topic',
        targetId: t.id,
        targetTitle: t.title,
        reason: reason,
        detail: detail,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('举报已提交，管理员会尽快处理')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.message.isEmpty ? '举报提交失败，请稍后重试' : e.message,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('举报提交失败，请稍后重试')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final t = _topic;
    // 键盘高度：bottomNavigationBar 不会自动被顶起，手动拿 viewInsets。
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_outlined, size: 20),
        ),
        title: const Text('帖子详情'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_outlined),
            tooltip: '刷新',
            onPressed: _loadAll,
          ),
          if (t != null)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_horiz_rounded),
              tooltip: '更多',
              onSelected: (value) {
                if (value == 'edit') {
                  _openEdit();
                } else if (value == 'delete') {
                  _deleteTopic();
                } else if (value == 'sticky') {
                  _toggleSticky();
                } else if (value == 'recommend') {
                  _toggleRecommend();
                } else if (value == 'copyLink') {
                  _copyTopicLink();
                } else if (value == 'report') {
                  _openReport();
                }
              },
              itemBuilder: (_) => [
                if (_isMyTopic)
                  const PopupMenuItem(value: 'edit', child: Text('编辑')),
                if (_isMyTopic || _isStaff)
                  const PopupMenuItem(value: 'delete', child: Text('删除')),
                if (_isStaff) ...[
                  PopupMenuItem(
                    value: 'sticky',
                    child: Text(t.sticky ? '取消置顶' : '置顶'),
                  ),
                  PopupMenuItem(
                    value: 'recommend',
                    child: Text(t.recommend ? '取消推荐' : '推荐'),
                  ),
                ],
                // 普通用户可见的固定项
                const PopupMenuItem(value: 'copyLink', child: Text('复制链接')),
                const PopupMenuItem(value: 'report', child: Text('举报')),
              ],
            ),
        ],
      ),
      body: Stack(
        children: [
          _buildBody(context),
          if (_shouldShowBirthday)
            const IgnorePointer(child: _BirthdayConfetti()),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: keyboardInset),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: _buildCommentInput(palette),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final palette = AppPalette.of(context);

    if (_loading && _topic == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _topic == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('加载失败'),
            const SizedBox(height: 8),
            ElevatedButton(onPressed: _loadAll, child: const Text('重试')),
          ],
        ),
      );
    }
    final t = _topic;
    if (t == null) return const SizedBox.shrink();

    return ListView(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        _buildHeader(t, palette),
        const SizedBox(height: 12),
        _buildContent(t, palette),
        if (t.imageList.isNotEmpty) ...[
          const SizedBox(height: 12),
          TopicImageGrid(images: t.imageList),
        ],
        const SizedBox(height: 12),
        _buildStats(t, palette),
        const SizedBox(height: 6),
        ..._buildComments(palette),
      ],
    );
  }

  Widget _buildHeader(Topic t, AppPalette palette) {
    final u = t.user;
    return GestureDetector(
      onTap: u == null
          ? null
          : () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => UserProfilePage(userId: u.id),
                ),
              ),
      child: Row(
        children: [
          UserAvatar(url: u?.avatar ?? '', name: u?.nickname ?? '', size: 42),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      u?.nickname ?? '匿名',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: palette.text,
                      ),
                    ),
                    if (u != null && u.isStaff) ...[
                      const SizedBox(width: 6),
                      StaffChip(isOwner: u.roles.any((r) => r.toLowerCase() == 'owner')),
                    ],
                    if (u != null && BadgeCache.instance.get(u.id) != null) ...[
                      const SizedBox(width: 4),
                      BadgeChip(badge: BadgeCache.instance.get(u.id)!),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  timeAgo(t.createTime),
                  style: TextStyle(fontSize: 12, color: palette.text3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(Topic t, AppPalette palette) {
    return RichContent(raw: t.content);
  }

  Widget _buildStats(Topic t, AppPalette palette) {
    const likedColor = Color(0xFFE5484D);
    return Row(
      children: [
        _Stat(value: compact(t.viewCount), label: '浏览'),
        const SizedBox(width: 16),
        _Stat(value: compact(t.commentCount), label: '评论'),
        const SizedBox(width: 16),
        // 点赞：一人一赞，再点取消；同时喂给头条算法
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _toggleLike,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  // 基线字体里没有 favorite_rounded（实心），靠颜色区分已赞
                  Icons.favorite_border_rounded,
                  size: 17,
                  color: _liked ? likedColor : palette.text3,
                ),
                const SizedBox(width: 4),
                Text(
                  _likeCount > 0 ? compact(_likeCount) : '点赞',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: _liked ? FontWeight.w600 : FontWeight.w500,
                    color: _liked ? likedColor : palette.text3,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_onHeadline) ...[
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
            decoration: BoxDecoration(
              color: const Color(0x14FF7A45),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.local_fire_department_rounded,
                  size: 12,
                  color: Color(0xFFFF7A45),
                ),
                SizedBox(width: 2),
                Text(
                  '头条',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFFF7A45),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildComments(AppPalette palette) {
    final header = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        '评论 ${compact(_comments.length)}',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
      ),
    );

    if (_commentsLoading) {
      return [
        header,
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (_comments.isEmpty) {
      return [
        header,
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: Text('还没有评论，快来抢沙发吧',
                style: TextStyle(color: palette.text3)),
          ),
        ),
      ];
    }

    return [
      header,
      for (var i = 0; i < _comments.length; i++)
        _CommentTile(
          comment: _comments[i],
          canDelete: _canDeleteComment(_comments[i]),
          canDeleteReplies: _canDeleteComment,
          onDelete: () => _deleteComment(_comments[i], i),
          onDeleteReply: (c) => _deleteComment(c, -1),
          onReply: () => _startReply(_comments[i]),
          onReplyChild: _startReply,
        ),
      if (!_commentsHasMore && _comments.isNotEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: Text('没有更多评论了',
                style: TextStyle(fontSize: 12, color: palette.text3)),
          ),
        ),
    ];
  }

  Widget _buildCommentInput(AppPalette palette) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // 回复上下文提示：正在回复谁，可点击取消
          if (_quoteNickname != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(Icons.reply_rounded, size: 14, color: palette.primary),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '回复 @$_quoteNickname',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.primary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: _cancelReply,
                    child: Icon(Icons.close, size: 16, color: palette.text3),
                  ),
                ],
              ),
            ),
          if (_commentImages.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                height: 56,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _commentImages.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, i) => _CommentThumb(
                    url: _commentImages[i],
                    onRemove: () {
                      setState(() => _commentImages.removeAt(i));
                    },
                  ),
                ),
              ),
            ),
          if (_uploadingImages > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                height: 56,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _uploadingImages,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, _) => const _CommentThumbUploading(),
                ),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _commentController,
                  focusNode: _commentFocus,
                  // 游客只读：点击输入框直接去登录，不再让用户先输入再失败
                  readOnly: !Session.instance.isLoggedIn,
                  onTap: _onCommentInputTap,
                  maxLength: _maxCommentLength,
                  maxLines: 6,
                  minLines: 1,
                  decoration: InputDecoration(
                    hintText: Session.instance.isLoggedIn ? '说点什么...' : '登录后参与评论',
                    hintStyle: TextStyle(color: palette.text3),
                    border: InputBorder.none,
                    isDense: true,
                    counterText: '',
                  ),
                  onSubmitted: (_) => _submitComment(),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.image_outlined, size: 22),
                onPressed: _pickAndUploadCommentImage,
                tooltip: '上传图片',
              ),
              FilledButton(
                onPressed: _sending ? null : _submitComment,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  minimumSize: const Size(0, 36),
                ),
                child: _sending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('发送'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: palette.text)),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(fontSize: 12, color: palette.text3)),
      ],
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    this.canDelete = false,
    this.onDelete,
    this.onReply,
    this.isChild = false,
    this.canDeleteReplies,
    this.onDeleteReply,
    this.onReplyChild,
  });

  final Comment comment;
  final bool canDelete;
  final VoidCallback? onDelete;
  final VoidCallback? onReply;
  final bool isChild;

  /// 楼中楼里点「回复」：回复的是这条二级评论的作者，而不是整楼楼主。
  /// 第二个参数是所在楼一级评论作者昵称，用于子评论 user 为空时兜底。
  final void Function(Comment, String)? onReplyChild;

  /// 子评论的删除权限判断函数（父 State 传进来，用于渲染 replies）。
  final bool Function(Comment)? canDeleteReplies;

  /// 删除子评论的回调（传 Comment 本身，父 State 负责调 API + 重新分组）。
  final void Function(Comment)? onDeleteReply;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final u = comment.user;
    final avatarSize = isChild ? 28.0 : 34.0;

    // 「回复 @xxx」引用行：保留后端给的 quoteNickname，但防御脏数据——
    // 如果 quoteNickname 恰好是当前登录用户、而这条评论又不是自己发的，
    // 说明后端引用错了，直接不显示，避免看起来像「@ 自己」。
    final me = Session.instance.user;
    final quoteName = comment.quoteNickname;
    final authorId = comment.user?.id ?? '';
    final authorIdEncode = comment.user?.idEncode ?? '';
    final isMine = me != null &&
        (authorId == me.id ||
            (authorIdEncode.isNotEmpty && authorIdEncode == me.idEncode));
    final showQuote = quoteName != null &&
        quoteName.isNotEmpty &&
        !(me != null && quoteName == me.nickname && !isMine);

    return Padding(
      padding: EdgeInsets.symmetric(vertical: isChild ? 6 : 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: u == null
                ? null
                : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => UserProfilePage(userId: u.id),
                      ),
                    ),
            child: UserAvatar(
                url: u?.avatar ?? '',
                name: u?.nickname ?? '',
                size: avatarSize),
          ),
          SizedBox(width: isChild ? 8 : 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CommentHeaderRow(
                  comment: comment,
                  canDelete: canDelete,
                  onDelete: onDelete,
                  onReply: onReply,
                  palette: palette,
                  isChild: isChild,
                ),
                const SizedBox(height: 3),
                // 楼中楼回复：展示 "回复 @xxx" 引用（如果 quoteNickname 有值）
                if (comment.isReply && showQuote)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '回复 @$quoteName',
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.text3,
                      ),
                    ),
                  ),
                RichContent(raw: comment.content),
                if (comment.imageList.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 100,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: comment.imageList.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 4),
                      itemBuilder: (_, i) {
                        final img = comment.imageList[i];
                        final fullUrl = ApiConfig.media(img.display);
                        return GestureDetector(
                          onTap: () => showImageViewer(
                            context,
                            comment.imageList
                                .map((e) => ApiConfig.media(e.url))
                                .toList(),
                            initialIndex: i,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: RetryNetworkImage(
                              url: fullUrl,
                              width: 100,
                              height: 100,
                              fit: BoxFit.cover,
                              fallbackHeight: 100,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
                // 楼中楼：渲染 replies（缩进显示）
                if (comment.replies.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  _RepliesBlock(
                    key: ValueKey<int>(comment.id),
                    replies: comment.replies,
                    authorName: comment.user?.nickname ?? '',
                    canDeleteReplies: canDeleteReplies,
                    onDeleteReply: onDeleteReply,
                    onReply: onReply,
                    onReplyChild: onReplyChild,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 二级评论折叠区：默认只露 2 条，避免楼中楼太长把帖子正文挤走。
class _RepliesBlock extends StatefulWidget {
  const _RepliesBlock({
    super.key,
    required this.replies,
    this.authorName = '',
    this.canDeleteReplies,
    this.onDeleteReply,
    this.onReply,
    this.onReplyChild,
  });

  final List<Comment> replies;

  /// 这一楼一级评论作者的昵称（子评论 user 为空时用于「回复 @xxx」兜底）。
  final String authorName;
  final bool Function(Comment)? canDeleteReplies;
  final void Function(Comment)? onDeleteReply;
  final VoidCallback? onReply;
  final void Function(Comment, String)? onReplyChild;

  @override
  State<_RepliesBlock> createState() => _RepliesBlockState();
}

class _RepliesBlockState extends State<_RepliesBlock> {
  static const int _collapsedCount = 2;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final replies = widget.replies;
    final collapsible = replies.length > _collapsedCount;
    final visible = (collapsible && !_expanded)
        ? replies.take(_collapsedCount).toList()
        : replies;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.surface2,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < visible.length; i++) ...[
            _buildChild(visible[i]),
            if (i < visible.length - 1)
              Divider(height: 12, color: palette.line),
          ],
          if (collapsible)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: palette.primary,
                  textStyle: const TextStyle(fontSize: 12),
                ),
                child: Text(
                  _expanded ? '收起' : '展开全部 ${replies.length} 条',
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildChild(Comment child) {
    final canDelete = widget.canDeleteReplies?.call(child) ?? false;
    return _CommentTile(
      comment: child,
      canDelete: canDelete,
      onDelete: canDelete && widget.onDeleteReply != null
          ? () => widget.onDeleteReply!(child)
          : null,
      isChild: true,
      onReply: widget.onReplyChild == null
          ? null
          : () => widget.onReplyChild!(child, widget.authorName),
      canDeleteReplies: widget.canDeleteReplies,
      onDeleteReply: widget.onDeleteReply,
    );
  }
}

/// 评论首行：左侧昵称+身份（Expanded，被挤压时截断昵称），右侧时间+操作（不被挤压）。
class _CommentHeaderRow extends StatelessWidget {
  const _CommentHeaderRow({
    required this.comment,
    required this.palette,
    this.canDelete = false,
    this.onDelete,
    this.onReply,
    this.isChild = false,
  });

  final Comment comment;
  final AppPalette palette;
  final bool canDelete;
  final VoidCallback? onDelete;
  final VoidCallback? onReply;
  final bool isChild;

  @override
  Widget build(BuildContext context) {
    final u = comment.user;
    return Row(
      children: [
        // 左侧昵称 + chip — Expanded，空间不够时昵称截断
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  u?.nickname ?? '匿名',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: isChild ? 12 : 13,
                      color: palette.text),
                ),
              ),
              const SizedBox(width: 6),
              if (u != null && u.isStaff) ...[
                StaffChip(
                    isOwner: u.roles.any((r) => r.toLowerCase() == 'owner')),
                const SizedBox(width: 4),
              ],
              if (u != null && BadgeCache.instance.get(u.id) != null)
                BadgeChip(badge: BadgeCache.instance.get(u.id)!),
            ],
          ),
        ),
        // 右侧操作组 — mainAxisSize min，不被挤压
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              timeAgo(comment.createTime),
              style: TextStyle(fontSize: 11, color: palette.text3),
            ),
            if (onReply != null) ...[
              const SizedBox(width: 4),
              _ActionIcon(
                icon: Icons.comment_bank_outlined,
                label: '回复',
                onTap: onReply!,
                color: palette.primary,
              ),
            ],
            if (canDelete) ...[
              const SizedBox(width: 2),
              _ActionIcon(
                icon: Icons.close,
                label: '删除',
                onTap: onDelete!,
                color: palette.text2,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// 评论操作按钮：48×48 点击区（Material 规范），图标+文字，InkWell 涟漪反馈。
/// 解决 tree-shaking 丢失 glyph + 16px 图标隐形 + text3 太灰 三大问题。
class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CommentThumb extends StatelessWidget {
  const _CommentThumb({required this.url, required this.onRemove});
  final String url;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: CachedNetworkImage(
            imageUrl: ApiConfig.media(url),
            width: 56,
            height: 56,
            fit: BoxFit.cover,
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          child: GestureDetector(
            onTap: onRemove,
            child: Container(
              width: 18,
              height: 18,
              decoration: const BoxDecoration(
                color: Colors.black54,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.close, size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

class _CommentThumbUploading extends StatelessWidget {
  const _CommentThumbUploading();

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: palette.surface2,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Center(
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: palette.primary),
        ),
      ),
    );
  }
}

/// 🎂 生日彩蛋：背景不断掉落 emoji（性能优化版）。
/// 单个 AnimationController + 静态配置，避免每个 emoji 起 controller 鬼畜。
class _BirthdayConfetti extends StatefulWidget {
  const _BirthdayConfetti();

  @override
  State<_BirthdayConfetti> createState() => _BirthdayConfettiState();
}

class _BirthdayConfettiState extends State<_BirthdayConfetti>
    with SingleTickerProviderStateMixin {
  static const _emojis = ['🎂', '🎉', '🎁', '🎈', '✨', '🍰', '🥳'];
  static const _count = 18;

  late final AnimationController _ctrl;
  late final List<_EmojiSpec> _specs;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6500),
    )..repeat();
    _specs = List.generate(_count, (i) {
      final r = math.Random(42 + i);
      return _EmojiSpec(
        emoji: _emojis[i % _emojis.length],
        x: r.nextDouble(),
        size: 22 + r.nextInt(16).toDouble(),
        delay: r.nextDouble() * 0.35,
        wobbleAmp: 8 + r.nextDouble() * 12,
        wobbleFreq: 3 + r.nextDouble() * 3,
      );
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sw = MediaQuery.of(context).size.width;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) {
        return Stack(
          children: [
            for (final spec in _specs) _buildOne(spec, sw),
          ],
        );
      },
    );
  }

  Widget _buildOne(_EmojiSpec spec, double sw) {
    final total = _ctrl.value;
    final t = ((total - spec.delay) / (1 - spec.delay)).clamp(0.0, 1.0);
    final screenH = MediaQuery.of(context).size.height;
    final top = t * (screenH + 60) - 60;
    final wobble = math.sin(t * math.pi * 2 * spec.wobbleFreq) * spec.wobbleAmp;
    return Positioned(
      top: top,
      left: spec.x * sw + wobble,
      child: Opacity(
        opacity: 1 - t * 0.2,
        child: Text(spec.emoji, style: TextStyle(fontSize: spec.size)),
      ),
    );
  }
}

class _EmojiSpec {
  const _EmojiSpec({
    required this.emoji,
    required this.x,
    required this.size,
    required this.delay,
    required this.wobbleAmp,
    required this.wobbleFreq,
  });
  final String emoji;
  final double x;
  final double size;
  final double delay;
  final double wobbleAmp;
  final double wobbleFreq;
}



