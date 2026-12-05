import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/avatar.dart';
import '../widgets/state_views.dart';
import 'user_profile_page.dart';

/// 关注 / 粉丝列表。
///
/// [userId] 传 bbs-go 的编码 id；[type] 为 `followed`（TA 关注的人）
/// 或 `fans`（关注 TA 的人）。
class FollowListPage extends StatefulWidget {
  const FollowListPage({
    super.key,
    required this.userId,
    required this.type,
  });

  final String userId;
  final String type;

  @override
  State<FollowListPage> createState() => _FollowListPageState();
}

class _FollowListPageState extends State<FollowListPage> {
  List<FollowUser> _users = const [];
  bool _loading = true;
  String? _error;

  bool get _isFans => widget.type == 'fans';

  String get _title => _isFans ? '粉丝' : '关注';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = _isFans
          ? await ForumApi.fans(widget.userId)
          : await ForumApi.followed(widget.userId);
      if (!mounted) return;
      setState(() {
        _users = list;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请稍后重试';
        _loading = false;
      });
    }
  }

  void _openUser(FollowUser user) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => UserProfilePage(
          userId: user.id,
          nickname: user.nickname,
          avatar: user.avatar,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
        title: Text(_title),
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
      ),
      body: _buildBody(palette),
    );
  }

  Widget _buildBody(AppPalette palette) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ErrorState(message: _error!, onRetry: _load);
    }
    if (_users.isEmpty) {
      return EmptyState(
        title: _isFans ? '还没有粉丝' : '还没有关注的人',
        description: _isFans ? '多发帖，让更多人认识你' : '去别人的主页点个关注吧',
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: _users.length,
        separatorBuilder: (_, _) => Divider(
          height: 1,
          indent: 68,
          color: palette.line,
        ),
        itemBuilder: (_, i) {
          final user = _users[i];
          final desc = user.description.trim();
          return ListTile(
            onTap: () => _openUser(user),
            leading: UserAvatar(
              url: user.avatar,
              name: user.displayName,
              size: 40,
            ),
            title: Text(
              user.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: palette.text,
              ),
            ),
            subtitle: desc.isEmpty
                ? null
                : Text(
                    desc,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: palette.text3),
                  ),
          );
        },
      ),
    );
  }
}
