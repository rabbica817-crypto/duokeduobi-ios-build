import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../api/friend_api.dart';
import 'register_page.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _captchaCode = TextEditingController();

  Captcha? _captcha;
  Uint8List? _captchaBytes;
  bool _captchaLoading = false;
  bool _submitting = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCaptcha();
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _captchaCode.dispose();
    super.dispose();
  }

  Future<void> _loadCaptcha() async {
    if (_captchaLoading) return;
    setState(() => _captchaLoading = true);
    try {
      final captcha = await ForumApi.captcha();
      final bytes = Uint8List.fromList(captcha.bytes);
      if (!mounted) return;
      final hadCaptcha = _captcha != null;
      setState(() {
        _captcha = captcha;
        _captchaBytes = bytes;
        _captchaCode.clear();
        // 仅清掉「验证码本身加载失败」的提示，保留登录失败的原因
        if (!hadCaptcha) _error = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _captcha = null;
        _captchaBytes = null;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _captcha = null;
        _captchaBytes = null;
        _error = '验证码加载失败，点击图片重试';
      });
    } finally {
      if (mounted) setState(() => _captchaLoading = false);
    }
  }

  /// 去注册页。注册成功会直接带回已登录状态，所以这里按「登录成功」处理。
  Future<void> _openRegister() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const RegisterPage()),
    );
    if (!mounted) return;
    if (ok == true) {
      // 注册后 bbs-go 直接给 token，等同于登录成功，直接把登录页关掉
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    FocusScope.of(context).unfocus();

    final username = _username.text.trim();
    final password = _password.text;
    final captchaCode = _captchaCode.text.trim();

    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = '请输入用户名和密码');
      return;
    }
    if (captchaCode.isEmpty) {
      setState(() => _error = '请输入图片验证码');
      return;
    }
    if (_captcha == null) {
      setState(() => _error = '验证码已失效，正在重新获取');
      _loadCaptcha();
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await Session.instance.signIn(
        username: username,
        password: password,
        captchaId: _captcha!.id,
        captchaCode: captchaCode,
      );
      // 登录成功后再问一次好友开关。
      //
      // 启动时（main.dart）也同步过一次，但那时候用户还没登录，
      // 服务端只能回一个「未登录」的结果，拿不到真实入口配置。
      // 不在这里补一次，就会出现「已经登录了，好友入口还是不出现」。
      await FriendFeature.syncFromServer();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _submitting = false;
      });
      _loadCaptcha();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '登录失败，请稍后重试';
        _submitting = false;
      });
      _loadCaptcha();
    }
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
        title: const Text('登录'),
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
      ),
      body: SafeArea(
        top: false,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              22,
              10,
              22,
              bottomSafeInset(context) + 32,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: palette.primary,
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: const Icon(
                    Icons.forum_rounded,
                    color: Colors.white,
                    size: 27,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  '欢迎回来',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: palette.text,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '登录后即可签到、兑换积分商品',
                  style: TextStyle(fontSize: 13.5, color: palette.text2),
                ),
                const SizedBox(height: 26),
                _Label(text: '用户名'),
                const SizedBox(height: 7),
                TextField(
                  controller: _username,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  style: TextStyle(fontSize: 15, color: palette.text),
                  decoration: const InputDecoration(
                    hintText: '用户名或邮箱',
                    prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
                  ),
                ),
                const SizedBox(height: 16),
                _Label(text: '密码'),
                const SizedBox(height: 7),
                TextField(
                  controller: _password,
                  obscureText: _obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  style: TextStyle(fontSize: 15, color: palette.text),
                  decoration: InputDecoration(
                    hintText: '输入密码',
                    prefixIcon: const Icon(
                      Icons.lock_outline_rounded,
                      size: 20,
                    ),
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 20,
                        color: palette.text3,
                      ),
                      tooltip: _obscure ? '显示密码' : '隐藏密码',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _Label(text: '图片验证码'),
                const SizedBox(height: 7),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _captchaCode,
                        autocorrect: false,
                        enableSuggestions: false,
                        maxLength: 8,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _submit(),
                        style: TextStyle(fontSize: 15, color: palette.text),
                        decoration: const InputDecoration(
                          hintText: '输入图中字符',
                          counterText: '',
                          prefixIcon: Icon(Icons.verified_outlined, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Material(
                      color: palette.surface2,
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: _loadCaptcha,
                        child: SizedBox(
                          width: 120,
                          height: 49,
                          child: _captchaLoading
                              ? const Center(
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : _captchaBytes == null
                              ? Center(
                                  child: Text(
                                    '点击获取',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: palette.text3,
                                    ),
                                  ),
                                )
                              : Image.memory(
                                  _captchaBytes!,
                                  fit: BoxFit.fill,
                                  gaplessPlayback: true,
                                  errorBuilder: (context, error, stackTrace) =>
                                      Center(
                                        child: Text(
                                          '点击重试',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: palette.text3,
                                          ),
                                        ),
                                      ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '看不清？点击图片换一张（区分大小写）',
                  style: TextStyle(fontSize: 11.5, color: palette.text3),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 17,
                          color: AppColors.danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.45,
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _submitting ? null : _submit,
                    child: _submitting
                        ? const SizedBox(
                            width: 19,
                            height: 19,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('登录'),
                  ),
                ),
                const SizedBox(height: 18),
                Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '还没有账号？',
                        style: TextStyle(fontSize: 12.5, color: palette.text3),
                      ),
                      GestureDetector(
                        onTap: _openRegister,
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          // 加大点击热区，文字太小不好点
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 8,
                          ),
                          child: Text(
                            '立即注册',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: palette.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: AppPalette.of(context).text2,
      ),
    );
  }
}
