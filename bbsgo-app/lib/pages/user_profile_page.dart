import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/friend_api.dart';
import '../models/friend.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/avatar.dart';

/// 用户主页（看别人）。
///
/// 之前 App 里点头像没反应——因为根本没有这个页面。评论区和帖子作者
/// 的头像都点不动，想看某人的资料只能去好友页搜，而搜索又要求对方
/// 进过好友页（服务端已修，现在自动注册）。
///
/// 这一页只做三件事，够用就好：
///   1. 显示昵称和头像
///   2. 加好友 / 已申请 / 已是好友 的状态按钮
///   3. 发私信（好友之间）
///
/// ⚠️ 图标只能用 3.2.0 基线里已有的（见 knowledge-base/20）。
/// 用新图标会让 MaterialIcons 字体从 6540 字节变大，补丁直接发不出去。
/// 这里用到的 person_outline_rounded / check_rounded / mode_comment_outlined
/// / info_outline_rounded 都在基线里。
class UserProfilePage extends StatefulWidget {
  const UserProfilePage({
    super.key,
    required this.userId,
    this.nickname = '',
    this.avatar = '',
  });

  final String userId;
  final String nickname;
  final String avatar;

  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> {
  /// 这个人的资料快照（好友列表或申请里带的）。
  FriendProfile? _profile;
  /// 关系状态：好友 / 已申请 / 无关系。
  bool _isFriend = false;
  bool _isPending = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 拉一次 bootstrap，从里面找这个人。
  ///
  /// 为什么不单独做一个「查用户」接口：bbs-go 没有公开的用户查询 API，
  /// 服务端的 profiles 只是好友模块自己攒的快照。而 bootstrap 已经把
  /// 好友列表、待处理申请、发出去的申请都带回来了，够判断状态用。
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final boot = await FriendApi.bootstrap();
      FriendProfile? found;
      var isFriend = false;
      var isPending = false;

      // 先看好友列表
      for (final e in boot.friends) {
        if (e.profile.userId == widget.userId) {
          found = e.profile;
          isFriend = true;
          break;
        }
      }
      // 再看待处理 / 已发出的申请
      if (found == null) {
        for (final r in [...boot.requests, ...boot.outgoing]) {
          final other = r.from.userId == widget.userId ? r.from : r.to;
          if (other.userId == widget.userId) {
            found = other;
            isPending = r.status == 'pending';
            break;
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _profile = found;
        _isFriend = isFriend;
        _isPending = isPending;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : '加载失败';
        _loading = false;
      });
    }
  }

  Future<void> _addFriend() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // 把昵称和头像一起传过去：对方可能从没进过好友页，
      // 服务端快照里没有他，申请列表就只显示 idEncode。
      await FriendApi.sendRequest(
        widget.userId,
        nickname: widget.nickname,
        avatar: widget.avatar,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('好友申请已发出')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : '发送失败')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    // 昵称优先级：bootstrap 里的真昵称 > 进页面时传进来的昵称 > userId
    //
    // 注意不能直接用 _profile.displayName：它在昵称为空时会退回 userId，
    // 那是个 idEncode（像 3bOOH5x2WKg），显示出来就是乱码。
    // 所以这里先看 _profile.nickname 本身是不是空的。
    final profileName = _profile?.nickname ?? '';
    final nickname = profileName.isNotEmpty
        ? profileName
        : (widget.nickname.isNotEmpty ? widget.nickname : widget.userId);
    final avatar = (_profile?.avatar.isNotEmpty ?? false)
        ? _profile!.avatar
        : widget.avatar;

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
        title: const Text('用户主页'),
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        UserAvatar(url: avatar, name: nickname, size: 64),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                nickname,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: palette.text,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'ID ${widget.userId}',
                                style: TextStyle(fontSize: 12, color: palette.text3),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    if (_error != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: AppColors.danger.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.danger.withValues(alpha: 0.28),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.info_outline_rounded, size: 17, color: AppColors.danger),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                _error!,
                                style: TextStyle(fontSize: 13, color: AppColors.danger),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // 状态按钮
                    if (_isFriend)
                      _StatusBox(
                        icon: Icons.check_rounded,
                        text: '已是好友',
                        palette: palette,
                      )
                    else if (_isPending)
                      _StatusBox(
                        icon: Icons.info_outline_rounded,
                        text: '申请已发出，等对方处理',
                        palette: palette,
                      )
                    else
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _addFriend,
                          icon: const Icon(Icons.person_outline_rounded, size: 19),
                          label: Text(_busy ? '发送中…' : '加好友'),
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                          ),
                        ),
                      ),

                    if (_isFriend) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            // 聊天页要 threadId，这里没有，交给好友页处理
                            Navigator.of(context).maybePop();
                          },
                          icon: const Icon(Icons.mode_comment_outlined, size: 19),
                          label: const Text('在好友页聊天'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.primary,
                            side: BorderSide(color: palette.primary.withValues(alpha: 0.4)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 24),
                    Text(
                      '提示',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.text2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '加为好友后可以私信聊天。对方的资料和动态请到网页端查看。',
                      style: TextStyle(fontSize: 12.5, height: 1.6, color: palette.text3),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _StatusBox extends StatelessWidget {
  const _StatusBox({
    required this.icon,
    required this.text,
    required this.palette,
  });

  final IconData icon;
  final String text;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: palette.surface2,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: palette.line),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: palette.primary),
          const SizedBox(width: 10),
          Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: palette.text,
            ),
          ),
        ],
      ),
    );
  }
}
