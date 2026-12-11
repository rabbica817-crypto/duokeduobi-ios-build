import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../api/friend_api.dart';
import '../config/app_version.dart';
import '../config/features.dart';
import '../models/beta.dart';
import '../models/checkin.dart';
import '../models/shop.dart';
import '../models/user.dart';
import '../services/apk_updater.dart';
import '../services/image_picker.dart';
import '../services/notice_watcher.dart';
import '../services/notification_service.dart';
import '../services/patch_updater.dart';
import '../services/win_patch_service.dart';
import '../state/app_theme_controller.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/avatar.dart';
import 'activity_hall_page.dart';
import 'beta_page.dart';
import 'contract_page.dart';
import 'friend_page.dart';
import 'follow_list_page.dart';
import 'admin_page.dart';
import 'my_badges_page.dart';
import 'my_topics_page.dart';
import 'login_page.dart';

class MePage extends StatefulWidget {
  const MePage({super.key, required this.onOpenShop});

  final VoidCallback onOpenShop;

  @override
  State<MePage> createState() => MePageState();
}

class MePageState extends State<MePage> {
  CheckinState? _checkin;
  CheckinState? _formalCheckin;
  ShopSelf? _shop;
  BetaRank? _rank;
  bool _loading = false;
  bool _checking = false;
  bool _formalChecking = false;
  String? _syncError;
  String? _lastGainNote;

  /// 关注 / 粉丝数（bbs-go fans 接口拿不到时保持 null，页面回落到本地字段）。
  int? _followingCount;
  int? _fansCount;

  /// 刚保存的签名：本地先显示，避免等下一次 /api/user/current 刷新。
  String? _descriptionOverride;

  /// 积分明细默认只展示最近几条，点「展开全部」看完整流水。
  bool _ledgerExpanded = false;

  @override
  void initState() {
    super.initState();
    Session.instance.addListener(_onSessionChanged);
    reload();
    // 登录状态可能是恢复的，进页面就问一次「我是不是站长」
    _checkOwner();
  }

  @override
  void dispose() {
    Session.instance.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    setState(() {
      _descriptionOverride = null;
      _followingCount = null;
      _fansCount = null;
    });
    reload();
    // 登录/退出都会走到这里，必须重新问一次「我是不是站长」。
    // 只在 initState 问一次不够：那时 Session 可能还没从本地恢复 token，
    // whoami 会以「未登录」返回，入口就永远不出现了。
    _checkOwner();
  }

  Future<void> reload() async {
    final user = Session.instance.user;
    if (user == null) {
      if (!mounted) return;
      setState(() {
        _checkin = null;
        _shop = null;
        _syncError = null;
        _lastGainNote = null;
        _ledgerExpanded = false;
        _loading = false;
      });
      return;
    }

    if (mounted) {
      setState(() {
        _loading = _shop == null && _checkin == null;
        _syncError = null;
      });
    }

    CheckinState? checkin;
    CheckinState? formalCheckin;
    ShopSelf? shop;
    BetaRank? rank;
    String? error;
    int? followingCount;
    int? fansCount;

    Future<void> loadFollow() async {
      try {
        final myId = user.idEncode.isNotEmpty ? user.idEncode : user.id;
        final lists = await Future.wait([
          ForumApi.followed(myId),
          ForumApi.fans(myId),
        ]);
        followingCount = lists[0].length;
        fansCount = lists[1].length;
      } catch (_) {
        // 关注/粉丝数拿不到就不显示，不影响页面主体
      }
    }

    Future<void> loadCheckin() async {
      try {
        checkin = await ShopApi.checkinState();
      } on ApiException catch (e) {
        error ??= e.message;
      } catch (_) {
        error ??= '签到状态加载失败';
      }
    }

    Future<void> loadFormalCheckin() async {
      if (!ApiConfig.testMode) return;
      try {
        formalCheckin = await ShopApi.checkinState(formal: true);
      } catch (_) {
        // 正式服签到状态失败不影响测试服签到
      }
    }

    Future<void> loadShop() async {
      try {
        shop = await ShopApi.me();
      } on ApiException catch (e) {
        error ??= e.message;
      } catch (_) {
        error ??= '积分信息加载失败';
      }
    }

    Future<void> loadRank() async {
      try {
        rank = await BetaApi.rank(userId: user.id);
      } catch (_) {
        // 段位是锦上添花，失败不打断页面
      }
    }

    await Future.wait([
      loadCheckin(),
      loadFormalCheckin(),
      loadShop(),
      loadRank(),
      loadFollow(),
    ]);

    if (!mounted) return;
    setState(() {
      if (checkin != null) _checkin = checkin;
      if (formalCheckin != null) _formalCheckin = formalCheckin;
      if (shop != null) _shop = shop;
      if (rank != null) _rank = rank;
      if (followingCount != null) _followingCount = followingCount;
      if (fansCount != null) _fansCount = fansCount;
      _syncError = error;
      _loading = false;
    });
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _themeLabel() {
    final tc = AppThemeController.instance;
    switch (tc.themeId) {
      case 'orange':
        return tc.isUnlocked('orange') ? '橙色' : '已锁定';
      case 'bluepink':
        return tc.isUnlocked('bluepink') ? '蓝粉渐变' : '已锁定';
      case '1w8':
        return '蓝粉渐变';
      case 'default':
        return '默认';
    }
    // 未知 id（后端下发的新主题）：从目录里找名字，找不到再叫「默认」。
    for (final t in tc.catalog) {
      if (t['id'] == tc.themeId) {
        final name = t['name'];
        if (name is String && name.trim().isNotEmpty) return name.trim();
      }
    }
    return '默认';
  }

  Future<void> _openThemePicker() async {
    final tc = AppThemeController.instance;
    // 强制从服务端同步一次（以防换设备或新解锁了）
    if (Session.instance.isLoggedIn) {
      await tc.syncFromServer();
    }
    if (!mounted) return;

    // 合并：后端 catalog + 本地硬编码（新主题没部署后端也能看到）
    final localCatalog = <Map<String, dynamic>>[
      {'id': 'default',  'name': '默认',     'primary': '#557B79', 'price': 0,     'description': '品牌灰绿色'},
      {'id': 'orange',   'name': '橙色',     'primary': '#E8743B', 'price': 1888,  'description': '活力橙色'},
      {'id': 'bluepink', 'name': '蓝粉渐变', 'primary': '#B388FF', 'price': 18888, 'description': '冰蓝纸面+粉紫主色，深空蓝+亮粉焦点'},
    ];
    final server = tc.catalog;
    final byId = <String, Map<String, dynamic>>{};
    for (final t in server) {
      final id = t['id'] as String?;
      if (id != null) byId[id] = t;
    }
    for (final t in localCatalog) {
      final id = t['id'] as String;
      if (!byId.containsKey(id)) byId[id] = t;
    }
    final catalog = localCatalog.map((t) => byId[t['id']]).whereType<Map<String, dynamic>>().toList();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('选择主题色'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: catalog.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final t = catalog[i];
              final id = t['id'] as String? ?? '';
              final name = t['name'] as String? ?? id;
              final price = (t['price'] as num?)?.toInt() ?? 0;
              final desc = t['description'] as String? ?? '';
              final unlocked = tc.isUnlocked(id);
              final selected = tc.themeId == id;

              return InkWell(
                onTap: () async {
                  if (selected) {
                    Navigator.pop(ctx);
                    return;
                  }
                  if (!unlocked) {
                    final me = Session.instance.user;
                    if (me == null) {
                      _toast('请先登录');
                      return;
                    }
                    if (price > 0) {
                      final confirm = await showDialog<bool>(
                        context: ctx,
                        builder: (c) => AlertDialog(
                          title: Text('解锁 $name'),
                          content: Text('花费 $price 积分解锁「$name」主题？\n\n$desc'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(c, false),
                                child: const Text('取消')),
                            FilledButton(
                                onPressed: () => Navigator.pop(c, true),
                                child: const Text('确认解锁')),
                          ],
                        ),
                      );
                      if (confirm != true) return;
                    }
                    final r = await tc.unlock(id, price: price);
                    if (!r.ok) {
                      if (ctx.mounted) _toast(r.errMsg ?? '解锁失败');
                      return;
                    }
                  }
                  await tc.switchTo(id);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: selected ? AppColors.primary : Colors.transparent),
                    borderRadius: BorderRadius.circular(10),
                    color: selected
                        ? AppColors.primary.withValues(alpha: 0.1)
                        : Colors.transparent,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: id == 'orange'
                              ? const Color(0xFFE8743B)
                              : AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('$name${selected ? '（当前）' : ''}',
                                style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(desc,
                                style: Theme.of(ctx).textTheme.bodySmall),
                          ],
                        ),
                      ),
                      if (!unlocked)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.warn.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text('$price 积分',
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w600)),
                        )
                      else if (price > 0)
                        const Icon(Icons.lock_open, size: 18, color: Colors.green)
                      else
                        const Text('免费',
                            style: TextStyle(fontSize: 12, color: Colors.grey)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  /// 手动检查更新。整包（3.0.0+ 的自更新）优先，其次 Shorebird 补丁：
  /// 有新整包时补丁是给旧版本打的，先让人升级；没有整包才走补丁流程。
  Future<void> _manualCheckUpdate() async {
    // Windows 没有 APK / Shorebird，走单文件启动器的补丁机制。
    if (Platform.isWindows) {
      await WinPatchService.instance.checkManually(context);
      return;
    }

    final apkResult = await ApkUpdater.instance.manualCheck(context);
    if (!mounted) return;
    switch (apkResult) {
      case ApkCheckResult.handled:
      case ApkCheckResult.dismissed:
        // 整包弹框已经跟用户交流过了（装了 / 用户选了稍后），到此为止
        return;
      case ApkCheckResult.busy:
        _toast('更新正在进行中，请稍候');
        return;
      case ApkCheckResult.failed:
      case ApkCheckResult.upToDate:
        break; // 没有整包更新，继续查补丁
    }

    final result = await PatchUpdater.instance.manualCheck(context);
    if (!mounted) return;
    switch (result) {
      case ManualCheckResult.upToDate:
        final patch = PatchUpdater.instance.currentPatch.value;
        final level = testPatchDisplayLevel(patch);
        _toast(level > 0 ? '已是最新（当前补丁 L$level）' : '已是最新版本');
        break;
      case ManualCheckResult.unavailable:
        _toast('当前安装包不支持热更新');
        break;
      case ManualCheckResult.failed:
        _toast('检查失败，请检查网络后重试');
        break;
      case ManualCheckResult.busy:
        _toast('更新正在进行中，请稍候');
        break;
      case ManualCheckResult.handled:
      case ManualCheckResult.dismissed:
        break;
    }
  }

  Future<void> _openLogin() async {
    final result = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (context) => const LoginPage()));
    if (result == true) {
      _toast('登录成功');
      await reload();
    }
  }

  /// 打开活动大厅（众测平台入口 + 每日签到等活动的集合页）。
  Future<void> _openActivity() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const ActivityHallPage()),
    );
    // 回来刷新一下：活动页里可能签了到 / 补了签，让本页的连签数同步。
    if (mounted) await reload();
  }

  /// 打开众测平台。
  Future<void> _openBeta() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const BetaPage()),
    );
  }

  /// 身份牌页。站长发放的称号在这里选择佩戴。
  /// 我是不是 owner。由服务端 whoami 判定，登录后拉一次。
  bool _isOwner = false;

  /// 问服务端「我是不是站长」。
  /// 不在客户端看 roles：服务端判定还含 config.admins 白名单，
  /// 两边不一致会出现「看不到入口但能调接口」。
  Future<void> _checkOwner() async {
    try {
      final r = await ShopApi.whoami();
      if (mounted && _isOwner != r.isOwner) {
        setState(() => _isOwner = r.isOwner);
      }
    } catch (_) {
      // 网络问题不影响页面，下次再试
    }
  }

  /// 管理后台。只有 owner 能进。
  Future<void> _openAdmin() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const AdminPage()),
    );
    if (mounted) await reload();
  }

  Future<void> _openBadges() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const MyBadgesPage()),
    );
    // 回来刷新一下，佩戴状态可能变了
    if (mounted) setState(() {});
  }

  /// 我的帖子。集中看自己发过的帖子，方便回来看回复。
  Future<void> _openMyTopics() async {
    final user = Session.instance.user;
    if (user == null) {
      await _openLogin();
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => MyTopicsPage(userId: user.id)),
    );
  }

  /// 好友中心。入口本身由 FriendFeature 控制，这里只管跳转。
  Future<void> _openFriend() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const FriendPage()),
    );
  }

  Future<void> _doCheckIn({bool formal = false}) async {
    if (formal ? _formalChecking : _checking) return;
    final current = formal ? _formalCheckin : _checkin;
    if (current != null && current.signedToday) return;

    if (formal) {
      setState(() => _formalChecking = true);
    } else {
      setState(() => _checking = true);
    }
    try {
      final result = await ShopApi.checkin(formal: formal);
      final detail = result.detail;
      final parts = <String>[];
      if (detail != null) {
        if (detail.gainedBase > 0) parts.add('+${detail.gainedBase}');
        if (detail.pctPoints > 0) parts.add('连签 +${detail.pctPoints}');
        if (detail.cards > 0) parts.add('补签卡 +${detail.cards}');
      }
      var message = parts.isEmpty ? '签到成功' : '签到成功 ${parts.join(' · ')}';
      if (detail?.double == true) message = '首签双倍！$message';
      if (detail != null && detail.rate.isNotEmpty && detail.rate != '100%') {
        message = '$message（按 ${detail.rate} 折算）';
      }
      final gained = result.gained > 0
          ? result.gained
          : ((detail?.gainedBase ?? 0) + (detail?.pctPoints ?? 0));
      if (gained > 0) {
        setState(() {
          _lastGainNote =
              '本次实得 +$gained 分${detail?.double == true ? '（首签双倍）' : ''}';
        });
      }
      _toast(message);
      await reload();
    } on ApiException catch (error) {
      _toast(error.message);
    } catch (_) {
      _toast('签到失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() {
          if (formal) {
            _formalChecking = false;
          } else {
            _checking = false;
          }
        });
      }
    }
  }

  /// 换头像（由 AppFeatures.enableAvatarChange 控制入口）。
  /// 流程：选图 → uploadImage 拿到相对 URL → updateAvatar → refreshUser。
  Future<void> _changeAvatar() async {
    final path = await ImagePickerService.pick();
    if (path == null || !mounted) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('更换头像'),
        content: const Text('确认用这张图片作为新头像？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true), child: const Text('确定')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    _toast('正在上传...');
    String? url;
    try {
      url = await ForumApi.uploadImage(path);
    } on ApiException catch (e) {
      if (mounted) _toast(e.message);
      return;
    } catch (_) {
      if (mounted) _toast('上传失败，请稍后重试');
      return;
    }
    if (url == null) {
      if (mounted) _toast('上传未返回地址');
      return;
    }

    try {
      await ForumApi.updateAvatar(url);
      if (!mounted) return;
      await Session.instance.refreshUser();
      if (!mounted) return;
      _toast('头像已更新');
      setState(() {});
    } on ApiException catch (e) {
      if (mounted) _toast(e.message);
    } catch (_) {
      if (mounted) _toast('更新失败，请稍后重试');
    }
  }

  Future<void> _openBindDialog() async {
    final controller = TextEditingController(text: _shop?.gameId ?? '');
    final palette = AppPalette.of(context);
    final gameId = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        var saving = false;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> save() async {
              final value = controller.text.trim();
              if (value.isEmpty) {
                _toast('请填写游戏内 ID');
                return;
              }
              setDialogState(() => saving = true);
              try {
                await ShopApi.bindGame(value);
                if (!dialogContext.mounted) return;
                Navigator.of(dialogContext).pop(value);
              } on ApiException catch (error) {
                _toast(error.message);
                setDialogState(() => saving = false);
              } catch (_) {
                _toast('绑定失败，请稍后重试');
                setDialogState(() => saving = false);
              }
            }

            return AlertDialog(
              title: const Text('绑定游戏内 ID'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '兑换游戏内道具后，站长按这个 ID 发货。绑一次即可，之后兑换自动带出，随时可以改。',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: palette.text2,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    maxLength: 40,
                    style: TextStyle(fontSize: 14.5, color: palette.text),
                    decoration: const InputDecoration(
                      hintText: '游戏内角色 ID',
                      counterText: '',
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: saving ? null : save,
                  child: Text(saving ? '保存中…' : '保存'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    if (gameId != null) {
      _toast('已绑定，兑换时会自动带出');
      await reload();
    }
  }

  /// 编辑个人签名：最多 80 字，保存后本地先显示新值。
  Future<void> _editDescription() async {
    final user = Session.instance.user;
    if (user == null) return;
    final controller = TextEditingController(
      text: _descriptionOverride ?? user.description,
    );
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑签名'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(
            hintText: '介绍一下自己（最多 80 字）',
            border: OutlineInputBorder(),
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (saved == null || !mounted) return;
    final text = saved.length > 80 ? saved.substring(0, 80) : saved;
    try {
      await ShopApi.saveDescription(text);
      if (!mounted) return;
      setState(() => _descriptionOverride = text);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('签名已更新')));
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(e.message.isEmpty ? '保存失败' : e.message)),
        );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('保存失败，请稍后重试')));
    }
  }

  Future<void> _openFollowList(String type) async {
    final user = Session.instance.user;
    if (user == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FollowListPage(
          userId: user.idEncode.isNotEmpty ? user.idEncode : user.id,
          type: type,
        ),
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出登录？'),
        content: const Text('退出后需要重新输入账号密码才能签到和兑换。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await Session.instance.signOut();
    _toast('已退出登录');
    await reload();
  }

  String _formatLedgerTime(int ms) {
    // shop.mjs pushLedger: time = Date.now()  → 毫秒
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inDays == 0) {
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return '$h:$m';
    } else if (diff.inDays == 1) {
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return '昨天 $h:$m';
    } else if (diff.inDays < 7) {
      return '${diff.inDays} 天前';
    } else {
      final mo = dt.month.toString().padLeft(2, '0');
      final d = dt.day.toString().padLeft(2, '0');
      return '${dt.year}.$mo.$d';
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final user = Session.instance.user;
    final ready = Session.instance.ready;

    return AppScaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              bottomSafeInset(context) + 28,
            ),
            children: [
              Row(
                children: [
                  Text(
                    '我的',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: palette.text,
                    ),
                  ),
                  const Spacer(),
                  if (_loading)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (!ready)
                const _RestoringCard()
              else if (user == null)
                _GuestHero(onLogin: _openLogin)
              else ...[
                _ProfileCard(
                  user: user,
                  shop: _shop,
                  rank: _rank,
                  description: _descriptionOverride,
                  onEditDescription: _editDescription,
                  onAvatarTap: AppFeatures.enableAvatarChange ? _changeAvatar : null,
                ),
                const SizedBox(height: 12),
                _CheckinCard(
                  checkin: _checkin,
                  checking: _checking,
                  label: ApiConfig.testMode ? '测试服签到' : null,
                  lastGainNote: _lastGainNote,
                  onTap: () => _doCheckIn(),
                ),
                if (ApiConfig.testMode) ...[
                  const SizedBox(height: 12),
                  _CheckinCard(
                    checkin: _formalCheckin,
                    checking: _formalChecking,
                    label: '正式服签到',
                    onTap: () => _doCheckIn(formal: true),
                  ),
                ],
                const SizedBox(height: 12),
                _StatsRow(
                  user: user,
                  checkin: _checkin,
                  points: _shop?.points,
                  followingCount: _followingCount,
                  fansCount: _fansCount,
                  onOpenTopics: _openMyTopics,
                  onOpenFollowed: () => _openFollowList('followed'),
                  onOpenFans: () => _openFollowList('fans'),
                ),
                if (_shop != null && _shop!.ledger.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _SectionTitle(text: '积分明细'),
                  const SizedBox(height: 6),
                  ...(_ledgerExpanded
                          ? _shop!.ledger
                          : _shop!.ledger.take(5))
                      .map((item) {
                    final isGain = item.delta > 0;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 12,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: palette.line,
                            width: 0.5,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.reason,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: palette.text,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _formatLedgerTime(item.time),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: palette.text3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '${isGain ? '+' : ''}${item.delta}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: isGain ? palette.primary : palette.text3,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  if (_shop!.ledger.length > 5)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Center(
                        child: TextButton(
                          onPressed: () => setState(
                            () => _ledgerExpanded = !_ledgerExpanded,
                          ),
                          child: Text(
                            _ledgerExpanded
                                ? '收起'
                                : '展开全部 ${_shop!.ledger.length} 条',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ),
                    ),
                ],
              ],
              if (_syncError != null && user != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 17,
                        color: palette.text3,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _syncError!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: palette.text3),
                        ),
                      ),
                      TextButton(onPressed: reload, child: const Text('重试')),
                    ],
                  ),
                ),
              ],
              if (ready) ...[
                const SizedBox(height: 16),
                _MenuCard(
                  user: user,
                  shop: _shop,
                  themeLabel: _themeLabel(),
                  onOpenShop: widget.onOpenShop,
                  onOpenActivity: _openActivity,
                  onOpenBeta: _openBeta,
                  onOpenBind: _openBindDialog,
                  onLogin: _openLogin,
                  onLogout: _confirmLogout,
                  onCheckUpdate: _manualCheckUpdate,
                  onOpenFriend: _openFriend,
                  onOpenBadges: _openBadges,
                  onOpenAdmin: _openAdmin,
                  onOpenMyTopics: _openMyTopics,
                  onOpenThemePicker: _openThemePicker,
                  isOwner: _isOwner,
                ),
              ],
              const SizedBox(height: 22),
              Center(
                // 补丁号直接从运行时的更新器读，不再手写。
                // 页脚出现 · 热更 L2 就说明补丁确实在跑（而不是「以为在跑」）。
                child: Platform.isWindows
                    ? Text(
                        '薪火计划论坛 · 原生客户端 $kAppVersionLabel'
                        '${WinPatchService.instance.currentLevel > 0 ? ' · 热更 L${WinPatchService.instance.currentLevel}' : ''}',
                        style: TextStyle(fontSize: 11.5, color: palette.text3),
                      )
                    : ValueListenableBuilder<int>(
                        valueListenable: PatchUpdater.instance.currentPatch,
                        builder: (_, patchNumber, _) => Text(
                          '薪火计划论坛 · 原生客户端 $kAppVersionLabel'
                          '${patchNumber > 0 ? ' · 热更 L${testPatchDisplayLevel(patchNumber)}' : ''}',
                          style: TextStyle(fontSize: 11.5, color: palette.text3),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RestoringCard extends StatelessWidget {
  const _RestoringCard();

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 46),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: softShadow(Theme.of(context).brightness),
      ),
      child: Column(
        children: [
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          const SizedBox(height: 14),
          Text(
            '正在恢复登录状态…',
            style: TextStyle(fontSize: 12.5, color: palette.text3),
          ),
        ],
      ),
    );
  }
}

class _GuestHero extends StatelessWidget {
  const _GuestHero({required this.onLogin});

  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 30, 22, 30),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: softShadow(Theme.of(context).brightness),
      ),
      child: Column(
        children: [
          Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              color: palette.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.person_outline_rounded,
              size: 32,
              color: palette.primary,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '还没有登录',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: palette.text,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '登录后可以签到、兑换积分商品',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: palette.text2),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onLogin,
              child: const Text('登录 / 注册'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.user,
    required this.shop,
    this.rank,
    this.description,
    this.onEditDescription,
    this.onAvatarTap,
  });

  final User user;
  final ShopSelf? shop;
  final BetaRank? rank;

  /// 刚保存的签名（null 时用 user.description）。
  final String? description;
  final VoidCallback? onEditDescription;
  final VoidCallback? onAvatarTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    final level = shop?.level ?? user.level;
    final maxLevel = shop?.maxLevel ?? 20;
    final exp = shop?.exp ?? user.exp;
    final nextAt = shop?.levelNextAt ?? user.expNeedForNextLevel;
    final isMax = shop?.isMaxLevel ?? user.isMaxLevel;
    final progress = shop != null
        ? shop!.levelProgress.clamp(0.0, 1.0)
        : (user.expProgressPercent / 100).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: softShadow(Theme.of(context).brightness),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 头像。onAvatarTap 非空时可点击（隐藏开关）。
              GestureDetector(
                onTap: onAvatarTap,
                child: Stack(
                  children: [
                    UserAvatar(url: user.avatar, name: user.displayName, size: 62),
                    if (onAvatarTap != null)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: palette.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: palette.surface,
                              width: 2.5,
                            ),
                          ),
                          child: const Icon(
                            Icons.camera_alt_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            user.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: palette.text,
                            ),
                          ),
                        ),
                        if (user.isStaff) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: palette.primarySoft,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '管理员',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: palette.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            (description ?? user.description).isEmpty
                                ? '还没有填写个人签名'
                                : (description ?? user.description),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.45,
                              color: palette.text3,
                            ),
                          ),
                        ),
                        if (onEditDescription != null)
                          TextButton(
                            onPressed: onEditDescription,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 24),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              foregroundColor: palette.primary,
                              textStyle: const TextStyle(fontSize: 11.5),
                            ),
                            child: const Text('编辑签名'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (rank != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: palette.primarySoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '众测 ${rank!.levelName}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: palette.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    rank!.nextThreshold == null
                        ? '累计 ${rank!.score} 分 · 已满级'
                        : '累计 ${rank!.score} 分 · 距 ${rank!.nextName} 还差 ${rank!.gap}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: palette.text3),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: palette.primarySoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Lv.$level',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: palette.primary,
                  ),
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  isMax
                      ? '$exp 经验 · 已满级'
                      : '$exp / ${nextAt > 0 ? nextAt : '—'} 经验',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 11.5, color: palette.text3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress.toDouble(),
              minHeight: 8,
              backgroundColor: palette.surface2,
              color: palette.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isMax
                ? '已经是最高等级（Lv.$maxLevel），经验每 30 天会衰减 10%'
                : '距离 Lv.${level + 1} 还差 ${nextAt - exp > 0 ? nextAt - exp : 0} 经验 · 获取积分同步涨经验',
            style: TextStyle(fontSize: 11, height: 1.45, color: palette.text3),
          ),
        ],
      ),
    );
  }
}

class _CheckinCard extends StatelessWidget {
  const _CheckinCard({
    required this.checkin,
    required this.checking,
    required this.onTap,
    this.label,
    this.lastGainNote,
  });

  final CheckinState? checkin;
  final bool checking;
  final VoidCallback onTap;
  /// 例如「测试服签到」「正式服签到」；为空时显示默认文案。
  final String? label;
  final String? lastGainNote;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final data = checkin;
    final signed = data?.signedToday ?? false;

    final title = data == null
        ? (label ?? '签到')
        : signed
        ? '${label ?? '签到'} · 今日已签到 · 连续 ${data.streak} 天'
        : '${label ?? '签到'} +${data.doubleActive ? data.points * 2 : data.points}'
              '${data.doubleActive ? '（首签双倍）' : ''}';

    final subtitle = data == null
        ? (checking ? '正在同步签到状态' : '登录后可参与每日签到')
        : signed
        ? (lastGainNote ??
              (data.detail != null && data.detail!.cards > 0
                  ? '补签卡 +${data.detail!.cards}'
                  : '明天再来，别断签'))
        : data.doubleActive
        ? '今天还没人签，现在签就是双倍'
        : data.streak > 0
        ? '已连续 ${data.streak} 天，别断了'
        : '每天签一次，连签还有额外奖励';

    return Material(
      color: signed
          ? AppColors.success.withValues(alpha: 0.1)
          : palette.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: (signed || checking) ? null : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.line),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: signed
                      ? AppColors.success.withValues(alpha: 0.16)
                      : palette.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  signed ? Icons.check_rounded : Icons.calendar_today_rounded,
                  size: 20,
                  color: signed ? AppColors.success : palette.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: palette.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: palette.text3),
                    ),
                  ],
                ),
              ),
              if (checking)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (!signed)
                Icon(
                  Icons.chevron_right_rounded,
                  color: palette.text3,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({
    required this.user,
    required this.checkin,
    required this.points,
    required this.onOpenTopics,
    this.followingCount,
    this.fansCount,
    this.onOpenFollowed,
    this.onOpenFans,
  });

  final User user;
  final CheckinState? checkin;
  final int? points;

  /// 点「帖子」数字进我的帖子列表。
  final VoidCallback onOpenTopics;

  /// 关注 / 粉丝数（接口没返回时用 null，粉丝回落到 user.fansCount）。
  final int? followingCount;
  final int? fansCount;
  final VoidCallback? onOpenFollowed;
  final VoidCallback? onOpenFans;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    Widget item(
      String value,
      String label, {
      VoidCallback? onTap,
      Color? valueColor,
      bool showChevron = false,
    }) {
      final column = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: valueColor ?? palette.text,
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 11, color: palette.text3),
              ),
              if (showChevron)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 12,
                  color: palette.text3,
                ),
            ],
          ),
        ],
      );
      if (onTap == null) return Expanded(child: column);
      return Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: column,
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          item(points == null ? '—' : '$points', '积分'),
          Container(width: 1, height: 24, color: palette.line),
          item(
            '${user.topicCount}',
            '帖子',
            onTap: onOpenTopics,
            valueColor: palette.primary,
            showChevron: true,
          ),
          Container(width: 1, height: 24, color: palette.line),
          item(
            followingCount == null ? '—' : '$followingCount',
            '关注',
            onTap: onOpenFollowed,
            showChevron: true,
          ),
          Container(width: 1, height: 24, color: palette.line),
          item(
            fansCount == null ? '${user.fansCount}' : '$fansCount',
            '粉丝',
            onTap: onOpenFans,
            showChevron: true,
          ),
          Container(width: 1, height: 24, color: palette.line),
          item('${checkin?.streak ?? 0}', '连续签到'),
        ],
      ),
    );
  }
}

class _MenuCard extends StatelessWidget {
  const _MenuCard({
    required this.user,
    required this.shop,
    required this.onOpenShop,
    required this.onOpenActivity,
    required this.onOpenBeta,
    required this.onOpenBind,
    required this.onLogin,
    required this.onLogout,
    required this.onCheckUpdate,
    required this.onOpenFriend,
    required this.onOpenBadges,
    required this.onOpenAdmin,
    required this.onOpenMyTopics,
    required this.isOwner,
    required this.onOpenThemePicker,
    required this.themeLabel,
  });

  final User? user;
  final ShopSelf? shop;
  final VoidCallback onOpenShop;
  final VoidCallback onOpenActivity;
  final VoidCallback onOpenBeta;
  final VoidCallback onOpenBind;
  final VoidCallback onLogin;
  final VoidCallback onLogout;
  final VoidCallback onCheckUpdate;
  final VoidCallback onOpenFriend;
  final VoidCallback onOpenBadges;
  final VoidCallback onOpenAdmin;
  final VoidCallback onOpenMyTopics;
  final VoidCallback onOpenThemePicker;
  final String themeLabel;
  final bool isOwner;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _MenuRow(
            icon: Icons.emoji_events_rounded,
            label: '活动大厅',
            onTap: onOpenActivity,
          ),
          if (user != null) ...[
            Divider(height: 1, color: palette.line, indent: 52),
            _MenuRow(
              icon: Icons.forum_outlined,
              label: '我的帖子',
              onTap: onOpenMyTopics,
            ),
          ],
          Divider(height: 1, color: palette.line, indent: 52),
          _MenuRow(
            icon: Icons.inventory_2_outlined,
            label: '众测平台',
            onTap: onOpenBeta,
          ),
          // 保密协议：仅登录用户可见；入口本身不判断是否在名单内，
          // 页面会给出「不在本期名单」的明确提示。
          if (user != null) ...[
            Divider(height: 1, color: palette.line, indent: 52),
            _MenuRow(
              icon: Icons.forum_outlined,
              label: '保密协议',
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (context) => const ContractPage()),
              ),
            ),
          ],
          // 身份牌：站长发的称号，佩戴后显示在名字旁边。
          // 图标用 emoji_events_rounded（基线内），避免改动字体裁剪。
          Divider(height: 1, color: palette.line, indent: 52),
          _MenuRow(
            icon: Icons.emoji_events_rounded,
            label: '身份牌',
            onTap: onOpenBadges,
          ),
          // 管理后台：只有 owner 能看到。
          // 是否显示由服务端 whoami 判定，不在客户端看 roles——
          // 服务端的管理员判定还包含 config.admins 白名单。
          if (isOwner) ...[
            Divider(height: 1, color: palette.line, indent: 52),
            _MenuRow(
              icon: Icons.inventory_2_outlined,
              label: '管理后台',
              onTap: onOpenAdmin,
            ),
          ],
          // 好友入口默认不渲染：3.1.0 整包预埋了完整的好友 + IM 代码，
          // 但 FriendFeature.compileDefault 为 false，界面上看不到任何入口。
          // 后续用补丁把开关打开即可，不需要再改原生代码或重发整包。
          // 图标复用 forum_outlined（基线内），避免改动 MaterialIcons 字体裁剪。
          ValueListenableBuilder<bool>(
            valueListenable: FriendFeature.enabled,
            builder: (context, on, _) {
              if (!on) return const SizedBox.shrink();
              return Column(
                children: [
                  Divider(height: 1, color: palette.line, indent: 52),
                  _MenuRow(
                    icon: Icons.forum_outlined,
                    label: '好友',
                    onTap: onOpenFriend,
                  ),
                ],
              );
            },
          ),
          Divider(height: 1, color: palette.line, indent: 52),
          _MenuRow(
            icon: Icons.storefront_outlined,
            label: '积分商城',
            trailing: user == null
                ? null
                : (shop == null ? '—' : '${shop!.points} 积分'),
            onTap: onOpenShop,
          ),
          // 通知开关放在登录判断外面：没登录也能先开权限，
          // 否则点了「不允许」之后，登录进来前没有任何地方能改
          Divider(height: 1, color: palette.line, indent: 52),
          const _NotifyRow(),
          // 主题色：免费的随便切，收费的要先花积分解锁
          Divider(height: 1, color: palette.line, indent: 52),
          _MenuRow(
            icon: Icons.palette_outlined,
            label: '主题色',
            trailing: themeLabel,
            onTap: onOpenThemePicker,
          ),
          // 检查更新放在登录判断外面：没登录也能查，属于设备级功能
          // 图标特意复用 refresh_rounded（本来就在用）：
          // 补丁不能包含资源变更，而新图标会改变 MaterialIcons 字体裁剪结果，
          // 导致 MaterialIcons-Regular.otf 与发布包不一致 → 补丁被拒发。
          Divider(height: 1, color: palette.line, indent: 52),
          _MenuRow(
            icon: Icons.refresh_rounded,
            label: '检查更新',
            trailing: Platform.isWindows &&
                    WinPatchService.instance.currentLevel > 0
                ? '$kAppVersionLabel · L${WinPatchService.instance.currentLevel}'
                : kAppVersionLabel,
            onTap: onCheckUpdate,
          ),
          if (user != null) ...[
            Divider(height: 1, color: palette.line, indent: 52),
            _MenuRow(
              icon: Icons.sports_esports_outlined,
              label: '游戏账号',
              trailing: (shop?.gameId.isNotEmpty ?? false)
                  ? shop!.gameId
                  : '未绑定',
              onTap: onOpenBind,
            ),
            Divider(height: 1, color: palette.line, indent: 52),
            _MenuRow(
              icon: Icons.logout_rounded,
              label: '退出登录',
              danger: true,
              onTap: onLogout,
            ),
          ] else ...[
            Divider(height: 1, color: palette.line, indent: 52),
            _MenuRow(
              icon: Icons.login_rounded,
              label: '登录 / 注册',
              onTap: onLogin,
            ),
          ],
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
    this.danger = false,
    this.onLongPress,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? trailing;
  final bool danger;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final color = danger ? AppColors.danger : palette.text;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: danger ? AppColors.danger : palette.text2,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: color,
                  ),
                ),
              ),
              if (trailing != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      trailing!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 12.5, color: palette.text3),
                    ),
                  ),
                ),
              Icon(Icons.chevron_right_rounded, size: 19, color: palette.text3),
            ],
          ),
        ),
      ),
    );
  }
}

/// 「通知提醒」这一行自带状态：进页面查一次权限，点一下按当前状态决定
/// 是去要权限、还是跳系统设置（用户拒绝过之后系统不再弹框，只能去设置里开）。
class _NotifyRow extends StatefulWidget {
  const _NotifyRow();

  @override
  State<_NotifyRow> createState() => _NotifyRowState();
}

class _NotifyRowState extends State<_NotifyRow> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final on = await NotificationService.status();
    if (!mounted) return;
    setState(() => _on = on);
  }

  Future<void> _tap() async {
    final on = await NotificationService.status();
    if (on) {
      // 已开启：点进去看看能不能改，直接跳系统设置
      await NotificationService.openSettings();
      return;
    }

    final granted = await NotificationService.request();
    if (!mounted) return;
    setState(() => _on = granted);
    if (granted) {
      await NoticeWatcher.check();
      return;
    }

    // 被拒了：系统不会再弹框，给个明确的去处
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('通知还没开'),
        content: const Text('众测反馈的处理进度、积分到账会通过系统通知提醒你。\n\n要去系统设置里手动打开吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('以后再说')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('去设置')),
        ],
      ),
    );
    if (go == true) await NotificationService.openSettings();
    if (mounted) await _load();
  }

  /// 长按发一条测试通知：站长自测「通知通道到底通不通」用，不用等真的有众测活动
  Future<void> _test() async {
    final ok = await NotificationService.show(
      id: 99001,
      title: '测试通知',
      body: '看到这条说明通知通道是通的。下拉通知栏确认一下。',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? '已发送，下拉通知栏看看' : '没有通知权限，发不出去'),
        duration: const Duration(seconds: 2),
      ),
    );
    await _load();
  }

  /// Windows 桌面端没有通知插件：点一下只给说明，不做任何系统调用。
  void _windowsUnsupported() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Windows 版暂未接入通知')));
  }

  @override
  Widget build(BuildContext context) {
    // Windows 端没有 bbsgo/notification 原生实现，入口禁用以防「点了没反应」，
    // 尾注说明原因，行样式与其他菜单保持一致。
    if (Platform.isWindows) {
      return _MenuRow(
        icon: Icons.notifications_none_rounded,
        label: '通知提醒',
        trailing: '暂未接入',
        onTap: _windowsUnsupported,
      );
    }
    return _MenuRow(
      icon: Icons.notifications_none_rounded,
      label: '通知提醒',
      trailing: _on == null ? '—' : (_on! ? '已开启' : '未开启'),
      onTap: _tap,
      onLongPress: _test,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: palette.text2,
        letterSpacing: 0.3,
      ),
    );
  }
}
