import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/friend_api.dart';
import '../models/friend.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/app_scaffold.dart';
import '../state/badge_cache.dart';
import '../widgets/avatar.dart';
import '../widgets/user_badge.dart';
import '../widgets/state_views.dart';
import 'friend_chat_page.dart';
import 'world_channel_view.dart';

/// 好友中心：世界 / 私信 / 好友 / 申请 四个标签。
///
/// 底部「世界频道」页使用（[withWorld] = true）：
/// 多一个世界频道标签，页面本身也不再带返回键。
class FriendPage extends StatefulWidget {
  const FriendPage({super.key, this.withWorld = false, this.embedded = false});

  /// 是否显示「世界」标签（测试服公共聊天）。
  final bool withWorld;

  /// 是否是底部导航页（true 时隐藏返回键）。
  final bool embedded;

  @override
  State<FriendPage> createState() => _FriendPageState();
}

class _FriendPageState extends State<FriendPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: widget.withWorld ? 4 : 3,
    vsync: this,
  );

  FriendBootstrap _data = FriendBootstrap.empty;
  bool _loading = true;
  bool _polling = false;
  String? _error;
  bool _searching = false;
  final _search = TextEditingController();
  List<FriendProfile> _searchResults = const [];

  @override
  void initState() {
    super.initState();
    _wasLoggedIn = Session.instance.isLoggedIn;
    // 未登录就别打接口：底部标签会常驻在 IndexedStack 里，
    // 401 会让长轮询立刻返回，变成死循环空转。
    if (_wasLoggedIn) {
      _load();
      _startListPolling();
    } else {
      _loading = false;
    }
    Session.instance.addListener(_onSessionChanged);
  }

  bool _wasLoggedIn = false;

  void _onSessionChanged() {
    final now = Session.instance.isLoggedIn;
    if (now && !_wasLoggedIn) {
      _wasLoggedIn = true;
      setState(() => _loading = true);
      _load();
      _startListPolling();
    } else if (!now && _wasLoggedIn) {
      _wasLoggedIn = false;
      _polling = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _polling = false;
    Session.instance.removeListener(_onSessionChanged);
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  /// 列表页实时刷新。
  ///
  /// 之前只有聊天页挂了长轮询，停在「好友 / 私信」列表时对方发来消息、
  /// 发来申请、接受申请，列表和红点都不动，非得下拉刷新。
  /// 这里补一条用户级长轮询：不指定 threadId，服务端盯着这个人，
  /// 名下任何变化都叫醒，收到后静默重拉一次。
  void _startListPolling() {
    if (_polling) return;
    _polling = true;
    unawaited(_listPollLoop());
  }

  Future<void> _listPollLoop() async {
    while (_polling && mounted) {
      if (!Session.instance.isLoggedIn) break;
      final changed = await FriendApi.poll(null);
      if (!mounted || !_polling) break;
      if (changed) {
        await _load();
      } else {
        // 请求失败（401/网络抖动）时 poll 会立刻返回 false，
        // 不加间隔就变成死循环狂打接口。
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = _data.friends.isEmpty && _data.threads.isEmpty;
        _error = null;
      });
    }
    try {
      final data = await FriendApi.bootstrap();
      if (!mounted) return;
      setState(() => _data = data);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '加载失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openChat(FriendThread thread) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => FriendChatPage(threadId: thread.id),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _handle(FriendRequest request, {required bool accept}) async {
    try {
      await FriendApi.handleRequest(request.id, accept: accept);
      _toast(accept ? '已添加好友' : '已拒绝');
      await _load();
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('操作失败，请稍后重试');
    }
  }

  Future<void> _doSearch() async {
    final keyword = _search.text.trim();
    if (keyword.isEmpty) return;
    setState(() => _searching = true);
    try {
      final list = await FriendApi.search(keyword);
      if (!mounted) return;
      setState(() => _searchResults = list);
      if (list.isEmpty) _toast('没找到匹配的用户');
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('搜索失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _addFriend(FriendProfile profile) async {
    try {
      await FriendApi.sendRequest(profile.userId);
      _toast('已发送好友申请');
      await _load();
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('发送失败，请稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AppScaffold(
      appBar: AppBar(
        leading: widget.embedded
            ? null
            : IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
                tooltip: '返回',
              ),
        title: Text(widget.withWorld ? '世界频道' : '好友'),
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
        actions: [
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, size: 21),
            tooltip: '刷新',
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: palette.primary,
          unselectedLabelColor: palette.text2,
          indicatorColor: palette.primary,
          tabs: [
            if (widget.withWorld) const Tab(text: '世界'),
            Tab(text: _tabLabel('私信', _data.threads.length)),
            Tab(text: _tabLabel('好友', _data.friends.length)),
            Tab(text: _tabLabel('申请', _data.requests.length)),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: TabBarView(
          controller: _tabs,
          children: [
            if (widget.withWorld) const WorldChannelView(),
            if (!Session.instance.isLoggedIn) ...[
              const _NeedLogin(),
              const _NeedLogin(),
              const _NeedLogin(),
            ] else ...[
              _buildThreads(palette),
              _buildFriends(palette),
              _buildRequests(palette),
            ],
          ],
        ),
      ),
    );
  }

  String _tabLabel(String name, int count) =>
      count > 0 ? '$name ($count)' : name;

  Widget _buildThreads(AppPalette palette) {
    if (_loading) return const LoadingRow(text: '正在加载');
    if (_error != null) {
      return ErrorState(message: _error!, onRetry: _load);
    }
    if (_data.threads.isEmpty) {
      return const EmptyState(title: '还没有会话', description: '成为好友后就能聊天了');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        itemCount: _data.threads.length,
        separatorBuilder: (context, index) =>
            Divider(height: 1, color: palette.line, indent: 72),
        itemBuilder: (context, index) {
          final t = _data.threads[index];
          return ListTile(
            leading: UserAvatar(url: t.peer.avatar, name: t.peer.displayName, size: 46),
            title: Row(
              children: [
                Expanded(
                  child: UserTitleRow(
                    name: t.peer.displayName,
                    badge: BadgeCache.instance.get(t.peer.userId),
                    nameStyle: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: palette.text,
                    ),
                  ),
                ),
                if (t.lastTime > 0)
                  Text(
                    timeAgo(t.lastTime),
                    style: TextStyle(fontSize: 11.5, color: palette.text3),
                  ),
              ],
            ),
            subtitle: Text(
              t.lastText.isEmpty ? '还没有消息' : t.lastText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: palette.text2),
            ),
            trailing: t.unread > 0
                ? Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: palette.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      t.unread > 99 ? '99+' : '${t.unread}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : null,
            onTap: () => _openChat(t),
          );
        },
      ),
    );
  }

  Widget _buildFriends(AppPalette palette) {
    if (_loading) return const LoadingRow(text: '正在加载');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  style: TextStyle(fontSize: 14, color: palette.text),
                  decoration: InputDecoration(
                    hintText: '搜索用户 id 或昵称加好友',
                    hintStyle: TextStyle(fontSize: 13.5, color: palette.text3),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    filled: true,
                    fillColor: palette.surface2,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onSubmitted: (_) => _doSearch(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _searching ? null : _doSearch,
                child: Text(_searching ? '…' : '搜索'),
              ),
            ],
          ),
        ),
        if (_searchResults.isNotEmpty)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: palette.surface2,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                for (final p in _searchResults)
                  ListTile(
                    dense: true,
                    leading: UserAvatar(url: p.avatar, name: p.displayName, size: 36),
                    title: Text(
                      p.displayName,
                      style: TextStyle(fontSize: 14, color: palette.text),
                    ),
                    trailing: TextButton(
                      onPressed: () => _addFriend(p),
                      child: const Text('加好友'),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: _data.friends.isEmpty
              ? const EmptyState(title: '还没有好友', description: '搜索用户 id 或昵称添加')
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    itemCount: _data.friends.length,
                    separatorBuilder: (context, index) =>
                        Divider(height: 1, color: palette.line, indent: 72),
                    itemBuilder: (context, index) {
                      final f = _data.friends[index];
                      return ListTile(
                        leading: UserAvatar(url: f.profile.avatar, name: f.profile.displayName, size: 44),
                        title: UserTitleRow(
                          name: f.profile.displayName,
                          badge: BadgeCache.instance.get(f.profile.userId),
                          nameStyle: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: palette.text,
                          ),
                        ),
                        subtitle: Text(
                          f.createTime > 0
                              ? '${timeAgo(f.createTime)}成为好友'
                              : '',
                          style: TextStyle(fontSize: 12, color: palette.text3),
                        ),
                        onTap: () => _openChatById(f.profile.userId),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  /// 从好友列表点进去：还没有会话，用对方 id 直接开一个。
  void _openChatById(String userId) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => FriendChatPage(peerUserId: userId),
      ),
    ).then((_) {
      if (mounted) _load();
    });
  }

  Widget _buildRequests(AppPalette palette) {
    if (_loading) return const LoadingRow(text: '正在加载');
    if (_data.requests.isEmpty) {
      return const EmptyState(title: '没有待处理的申请');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        itemCount: _data.requests.length,
        separatorBuilder: (context, index) =>
            Divider(height: 1, color: palette.line, indent: 72),
        itemBuilder: (context, index) {
          final r = _data.requests[index];
          return ListTile(
            leading: UserAvatar(url: r.from.avatar, name: r.from.displayName, size: 44),
            title: Text(
              r.from.displayName,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: palette.text,
              ),
            ),
            subtitle: Text(
              r.message.isEmpty ? '请求加你为好友' : r.message,
              style: TextStyle(fontSize: 12.5, color: palette.text2),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: () => _handle(r, accept: false),
                  child: const Text('拒绝'),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  onPressed: () => _handle(r, accept: true),
                  child: const Text('接受'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _NeedLogin extends StatelessWidget {
  const _NeedLogin();

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.person_outline_rounded, size: 44, color: palette.text3),
          const SizedBox(height: 12),
          Text(
            '登录后才能使用好友功能',
            style: TextStyle(fontSize: 14.5, color: palette.text2),
          ),
        ],
      ),
    );
  }
}
