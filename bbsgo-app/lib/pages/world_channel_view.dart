import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/friend_api.dart';
import '../models/friend.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/avatar.dart';
import '../widgets/state_views.dart';
import 'login_page.dart';

/// 世界频道：全服公共聊天。
///
/// 作为底部导航「世界频道」页的第一个标签使用，不自己带 AppBar。
/// 只支持文字；登录后才能看和发（服务端接口也是这么要求的）。
class WorldChannelView extends StatefulWidget {
  const WorldChannelView({super.key});

  @override
  State<WorldChannelView> createState() => _WorldChannelViewState();
}

class _WorldChannelViewState extends State<WorldChannelView> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  List<WorldMessage> _messages = const [];
  String _lastId = '';
  bool _loading = true;
  bool _sending = false;
  bool _polling = false;
  String? _error;

  bool get _loggedIn => Session.instance.isLoggedIn;
  bool _wasLoggedIn = false;

  @override
  void initState() {
    super.initState();
    _wasLoggedIn = _loggedIn;
    if (_loggedIn) {
      _load();
      _startPolling();
    } else {
      _loading = false;
    }
    Session.instance.addListener(_onSessionChanged);
  }

  void _onSessionChanged() {
    final now = _loggedIn;
    if (now && !_wasLoggedIn) {
      _wasLoggedIn = true;
      if (!mounted) return;
      setState(() => _loading = true);
      _load();
      _startPolling();
    } else if (!now && _wasLoggedIn) {
      _wasLoggedIn = false;
      _polling = false;
      if (mounted) setState(() => _messages = const []);
    }
  }

  @override
  void dispose() {
    _polling = false;
    Session.instance.removeListener(_onSessionChanged);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openLogin() async {
    // 登录成功后由 Session 监听统一触发重载，这里不用自己再拉一遍。
    await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (context) => const LoginPage()));
  }

  Future<void> _load({bool toBottom = false}) async {
    try {
      final list = await FriendApi.worldMessages();
      if (!mounted) return;
      final first = _messages.isEmpty;
      setState(() {
        _messages = list;
        _lastId = list.isEmpty ? '' : list.last.id;
        _loading = false;
        _error = null;
      });
      if (toBottom || first) _scrollToBottom();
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

  void _startPolling() {
    if (_polling || !_loggedIn) return;
    _polling = true;
    unawaited(_pollLoop());
  }

  Future<void> _pollLoop() async {
    while (_polling && mounted) {
      final changed = await FriendApi.worldPoll(_lastId);
      if (!mounted || !_polling) break;
      if (changed) await _load(toBottom: true);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send() async {
    if (_sending) return;
    final text = _input.text.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    try {
      final msg = await FriendApi.worldSend(text);
      if (!mounted) return;
      _input.clear();
      if (msg != null && !_messages.any((m) => m.id == msg.id)) {
        setState(() {
          _messages = [..._messages, msg];
          _lastId = msg.id;
        });
      }
      _scrollToBottom();
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('发送失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    if (!_loggedIn) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.forum_outlined, size: 44, color: palette.text3),
              const SizedBox(height: 12),
              Text(
                '登录后进入世界频道',
                style: TextStyle(fontSize: 15, color: palette.text2),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _openLogin, child: const Text('去登录')),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Expanded(child: _buildMessages(palette)),
        _buildInput(palette),
      ],
    );
  }

  Widget _buildMessages(AppPalette palette) {
    if (_loading) return const LoadingRow(text: '正在加载');
    if (_error != null && _messages.isEmpty) {
      return ErrorState(message: _error!, onRetry: _load);
    }
    if (_messages.isEmpty) {
      return const EmptyState(title: '世界频道还静悄悄', description: '来说第一句吧');
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      itemCount: _messages.length,
      itemBuilder: (context, index) {
        final m = _messages[index];
        final mine = m.mine;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            mainAxisAlignment:
                mine ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!mine) ...[
                UserAvatar(url: m.avatar, name: m.displayName, size: 32),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Column(
                  crossAxisAlignment:
                      mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    if (!mine)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3, left: 2),
                        child: Text(
                          '${m.displayName} · ${timeAgo(m.createTime)}',
                          style: TextStyle(fontSize: 11, color: palette.text3),
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 9,
                      ),
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.68,
                      ),
                      decoration: BoxDecoration(
                        color: mine ? palette.primary : palette.surface2,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(14),
                          topRight: const Radius.circular(14),
                          bottomLeft: Radius.circular(mine ? 14 : 4),
                          bottomRight: Radius.circular(mine ? 4 : 14),
                        ),
                      ),
                      child: Text(
                        m.text,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.45,
                          color: mine ? Colors.white : palette.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInput(AppPalette palette) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(top: BorderSide(color: palette.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _input,
              style: TextStyle(fontSize: 14.5, color: palette.text),
              maxLength: 500,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                counterText: '',
                hintText: '和全服的人聊聊…',
                hintStyle: TextStyle(fontSize: 14, color: palette.text3),
                isDense: true,
                filled: true,
                fillColor: palette.surface2,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
              ),
              onSubmitted: (_) => _send(),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _sending ? null : _send,
            child: Text(_sending ? '…' : '发送'),
          ),
        ],
      ),
    );
  }
}
