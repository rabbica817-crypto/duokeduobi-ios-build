import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_exception.dart';
import '../api/friend_api.dart';
import '../models/friend.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/avatar.dart';
import '../widgets/state_views.dart';

/// 一对一私信会话页。
///
/// 实时性靠长轮询：每轮向 `/friend-api/poll` 要一次，服务端最多挂 25 秒，
/// 有新消息立即返回；返回后立刻再发下一轮。页面销毁时必须停掉循环。
class FriendChatPage extends StatefulWidget {
  const FriendChatPage({super.key, this.threadId, this.peerUserId})
      : assert(
          threadId != null || peerUserId != null,
          'threadId 和 peerUserId 至少给一个',
        );

  /// 已有会话直接进。
  final String? threadId;

  /// 从好友列表进来时还没有会话，用对方 id 打开。
  final String? peerUserId;

  @override
  State<FriendChatPage> createState() => _FriendChatPageState();
}

class _FriendChatPageState extends State<FriendChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  FriendThread? _thread;
  List<FriendMessage> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _threadId;

  /// 轮询循环的开关。dispose 时必须置 false，否则 Future 会一直跑。
  bool _polling = false;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    _threadId = widget.threadId;
    _bootstrap();
  }

  @override
  void dispose() {
    _polling = false;
    _retry?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 首屏：有 threadId 就直接拉消息；没有就用 peerUserId 先建会话
  /// （服务端只有好友之间才允许发消息，所以这里先发一条空消息是不行的，
  ///  改为进入后让用户发第一条，发出去后服务端返回 threadId）。
  Future<void> _bootstrap() async {
    try {
      if (_threadId != null) {
        final r = await FriendApi.messages(_threadId!);
        if (!mounted) return;
        setState(() {
          _thread = r.thread;
          _messages = r.messages;
          _loading = false;
        });
        if (r.thread != null) {
          await FriendApi.markRead(_threadId!);
        }
        _startPolling();
      } else {
        if (!mounted) return;
        setState(() => _loading = false);
      }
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
    if (_polling || _threadId == null) return;
    _polling = true;
    unawaited(_pollLoop());
  }

  Future<void> _pollLoop() async {
    while (_polling && mounted) {
      final id = _threadId;
      if (id == null) break;
      final changed = await FriendApi.poll(id);
      if (!mounted || !_polling) break;
      if (changed) {
        await _reload();
      }
      // 没变化（超时返回）也立刻进下一轮；加一点点间隔避免空转
      if (!changed) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }

  Future<void> _reload() async {
    final id = _threadId;
    if (id == null) return;
    try {
      final r = await FriendApi.messages(id);
      if (!mounted) return;
      setState(() {
        _thread = r.thread;
        _messages = r.messages;
      });
      await FriendApi.markRead(id);
      _scrollToBottom();
    } catch (_) {
      // 轮询期间的偶发失败忽略，下一轮会补上
    }
  }

  void _scrollToBottom() {
    // 首次进入时列表还没挂载，hasClients 为 false；必须等一帧再判断，
    // 否则会停在第一条消息（反馈：私信默认从第一条开始）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send() async {
    if (_sending) return;
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final peer = widget.peerUserId ?? _thread?.peer.userId;
    if (peer == null || peer.isEmpty) {
      _toast('找不到对方，请返回重进');
      return;
    }
    setState(() => _sending = true);
    try {
      final msg = await FriendApi.send(peer, text);
      if (!mounted) return;
      _input.clear();
      if (msg != null) {
        setState(() {
          _messages = [..._messages, msg];
          _threadId = msg.threadId;
        });
        _scrollToBottom();
        // 第一条消息发出去后才有 threadId，这时才开始轮询
        _startPolling();
      }
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('发送失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final peerName = _thread?.peer.displayName ?? '聊天';

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
        title: Text(peerName),
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(child: _buildMessages(palette)),
            _buildInput(palette),
          ],
        ),
      ),
    );
  }

  Widget _buildMessages(AppPalette palette) {
    if (_loading) return const LoadingRow(text: '正在加载');
    if (_error != null) {
      return ErrorState(message: _error!, onRetry: _bootstrap);
    }
    if (_messages.isEmpty) {
      return const EmptyState(title: '还没有消息', description: '发一条打个招呼吧');
    }
    final meId = Session.instance.user?.id ?? '';
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      itemCount: _messages.length,
      itemBuilder: (context, index) {
        final m = _messages[index];
        final mine = m.mine(meId);
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            mainAxisAlignment:
                mine ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!mine) ...[
                UserAvatar(url: _thread?.peer.avatar ?? '', name: _thread?.peer.displayName ?? '', size: 30),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Container(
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
              ),
              if (mine) const SizedBox(width: 4),
            ],
          ),
        );
      },
    );
  }

  /// 桌面端回车发送；Shift+Enter 换行，输入法组字中不发送。
  KeyEventResult _handleEnter(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.enter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    final composing = _input.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    _send();
    return KeyEventResult.handled;
  }

  Widget _buildInput(AppPalette palette) {
    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, bottomSafeInset(context) + 8),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(top: BorderSide(color: palette.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: _handleEnter,
              child: TextField(
                controller: _input,
                maxLines: 4,
                minLines: 1,
                maxLength: 2000,
                style: TextStyle(fontSize: 14.5, color: palette.text),
                decoration: InputDecoration(
                  hintText: '发消息…',
                  counterText: '',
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
