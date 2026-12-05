import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/endpoints.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';

/// 注册页。
///
/// 为什么要有这一页：App 之前只做了登录，注册必须去网页端，装 App 的新用户
/// 直接卡在门口。这一页把整条链路补齐。
///
/// 字段和校验规则严格对齐 Web 端 `bbsgo-web/src/mobile/pages/Login.tsx`，
/// 两边表现必须一致，否则用户在 App 注册失败、去网页却能成功，会以为 App 坏了：
///   - 用户名：5-12 位，字母开头
///   - 昵称：非空
///   - 邮箱：非空（bbs-go 用它找回密码）
///   - 密码：至少 6 位
///   - 确认密码：必须一致
///   - 图片验证码：4 位
///
/// 注册成功后 bbs-go **直接返回 token**，所以这里不再要求用户登录一次，
/// 直接写入会话并返回 true，调用方按「已登录」处理即可。
class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _username = TextEditingController();
  final _nickname = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _rePassword = TextEditingController();
  final _captchaCode = TextEditingController();

  final _usernameFocus = FocusNode();
  final _nicknameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _rePasswordFocus = FocusNode();
  final _captchaFocus = FocusNode();

  Captcha? _captcha;
  bool _loadingCaptcha = false;
  bool _submitting = false;
  String? _error;
  bool _obscure1 = true;
  bool _obscure2 = true;

  @override
  void initState() {
    super.initState();
    unawaited(_reloadCaptcha());
  }

  @override
  void dispose() {
    _username.dispose();
    _nickname.dispose();
    _email.dispose();
    _password.dispose();
    _rePassword.dispose();
    _captchaCode.dispose();
    _usernameFocus.dispose();
    _nicknameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _rePasswordFocus.dispose();
    _captchaFocus.dispose();
    super.dispose();
  }

  Future<void> _reloadCaptcha() async {
    if (_loadingCaptcha) return;
    setState(() => _loadingCaptcha = true);
    try {
      final cap = await ForumApi.captcha();
      if (!mounted) return;
      setState(() {
        _captcha = cap;
        _captchaCode.clear();
      });
    } catch (_) {
      // 拿不到验证码不算致命：用户可以点「重试」，不必弹错误把页面搞脏
      if (!mounted) return;
      setState(() => _captcha = null);
    } finally {
      if (mounted) setState(() => _loadingCaptcha = false);
    }
  }

  /// 本地校验。规则和 Web 端一致，错误文案也尽量对齐。
  String? _validate() {
    final username = _username.text.trim();
    final nickname = _nickname.text.trim();
    final email = _email.text.trim();
    final password = _password.text;
    final rePassword = _rePassword.text;
    final code = _captchaCode.text.trim();

    if (username.isEmpty || password.isEmpty) return '请输入用户名和密码';
    if (!RegExp(r'^[A-Za-z]').hasMatch(username)) return '用户名需以字母开头';
    if (username.length < 5 || username.length > 12) return '用户名需 5-12 位';
    if (nickname.isEmpty) return '请输入昵称';
    if (nickname.length > 20) return '昵称最多 20 个字';
    if (email.isEmpty) return '请输入邮箱，注册必填（用于找回密码）';
    // 只做最基本的形状校验，真正的判定交给服务端
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return '邮箱格式不正确';
    }
    if (password.length < 6) return '密码至少 6 位';
    if (rePassword != password) return '两次输入的密码不一致';
    if (_captcha == null) return '验证码加载失败，请点图片重试';
    if (code.isEmpty) return '请输入图片验证码';
    return null;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    FocusScope.of(context).unfocus();

    final problem = _validate();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await Session.instance.signUp(
        username: _username.text.trim(),
        nickname: _nickname.text.trim(),
        email: _email.text.trim(),
        password: _password.text,
        rePassword: _rePassword.text,
        captchaId: _captcha!.id,
        captchaCode: _captchaCode.text.trim(),
      );
      if (!mounted) return;
      // 注册即登录，直接把结果交回去
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _submitting = false;
      });
      // 验证码一次性，失败后必须换新的，否则重试也不会成功
      unawaited(_reloadCaptcha());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '注册失败：$error';
        _submitting = false;
      });
      unawaited(_reloadCaptcha());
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
        title: const Text('注册'),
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
                    Icons.person_outline_rounded,
                    color: Colors.white,
                    size: 27,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  '创建账号',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: palette.text,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '注册后即可签到、兑换积分商品、加好友',
                  style: TextStyle(fontSize: 13.5, color: palette.text2),
                ),
                const SizedBox(height: 26),

                if (_error != null) ...[
                  _ErrorBox(message: _error!, palette: palette),
                  const SizedBox(height: 16),
                ],

                _Label(text: '用户名', palette: palette),
                const SizedBox(height: 8),
                TextField(
                  controller: _username,
                  focusNode: _usernameFocus,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _nicknameFocus.requestFocus(),
                  decoration: _decoration(
                    palette,
                    hint: '5-12 位，字母开头',
                    icon: Icons.person_outline_rounded,
                  ),
                ),
                const SizedBox(height: 16),

                _Label(text: '昵称', palette: palette),
                const SizedBox(height: 8),
                TextField(
                  controller: _nickname,
                  focusNode: _nicknameFocus,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _emailFocus.requestFocus(),
                  decoration: _decoration(
                    palette,
                    hint: '显示在帖子里的名字',
                    icon: Icons.mode_comment_outlined,
                  ),
                ),
                const SizedBox(height: 16),

                _Label(text: '邮箱', palette: palette),
                const SizedBox(height: 8),
                TextField(
                  controller: _email,
                  focusNode: _emailFocus,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _passwordFocus.requestFocus(),
                  decoration: _decoration(
                    palette,
                    hint: '用于找回密码',
                    icon: Icons.forum_outlined,
                  ),
                ),
                const SizedBox(height: 16),

                _Label(text: '密码', palette: palette),
                const SizedBox(height: 8),
                TextField(
                  controller: _password,
                  focusNode: _passwordFocus,
                  obscureText: _obscure1,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _rePasswordFocus.requestFocus(),
                  decoration: _decoration(
                    palette,
                    hint: '至少 6 位',
                    icon: Icons.lock_outline_rounded,
                  ).copyWith(
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscure1 = !_obscure1),
                      icon: Icon(
                        _obscure1
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 19,
                        color: palette.text3,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                _Label(text: '确认密码', palette: palette),
                const SizedBox(height: 8),
                TextField(
                  controller: _rePassword,
                  focusNode: _rePasswordFocus,
                  obscureText: _obscure2,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _captchaFocus.requestFocus(),
                  decoration: _decoration(
                    palette,
                    hint: '再输一次',
                    icon: Icons.lock_outline_rounded,
                  ).copyWith(
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscure2 = !_obscure2),
                      icon: Icon(
                        _obscure2
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 19,
                        color: palette.text3,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                _Label(text: '图片验证码', palette: palette),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _captchaCode,
                        focusNode: _captchaFocus,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _submit(),
                        maxLength: 6,
                        decoration: _decoration(
                          palette,
                          hint: '4 位数字',
                          icon: Icons.verified_outlined,
                        ).copyWith(counterText: ''),
                      ),
                    ),
                    const SizedBox(width: 12),
                    _CaptchaBox(
                      captcha: _captcha,
                      loading: _loadingCaptcha,
                      palette: palette,
                      onTap: _reloadCaptcha,
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    onPressed: _submitting ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: palette.primary.withValues(alpha: 0.45),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 19,
                            height: 19,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Text(
                            '注册并登录',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 18),

                Center(
                  child: Text(
                    '注册即表示同意社区规范\n请勿发布违法违规内容',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.text3,
                      height: 1.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _decoration(
    AppPalette palette, {
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 14, color: palette.text3),
      prefixIcon: Icon(icon, size: 19, color: palette.text3),
      filled: true,
      fillColor: palette.surface2,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: palette.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: palette.primary, width: 1.4),
      ),
    );
  }
}

/* ---------------- 局部组件 ---------------- */

class _Label extends StatelessWidget {
  const _Label({required this.text, required this.palette});

  final String text;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: palette.text2,
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message, required this.palette});

  final String message;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 17, color: AppColors.danger),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.danger,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 验证码图片框。点一下换一张——这是用户最习惯的交互。
class _CaptchaBox extends StatelessWidget {
  const _CaptchaBox({
    required this.captcha,
    required this.loading,
    required this.palette,
    required this.onTap,
  });

  final Captcha? captcha;
  final bool loading;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: loading ? null : onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        width: 108,
        height: 50,
        decoration: BoxDecoration(
          color: palette.surface2,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    if (loading) {
      return const Center(
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    final cap = captcha;
    if (cap == null) {
      return Center(
        child: Text(
          '点此重试',
          style: TextStyle(fontSize: 12, color: palette.text3),
        ),
      );
    }
    return Image.memory(
      Uint8List.fromList(cap.bytes),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => Center(
        child: Text(
          '点此重试',
          style: TextStyle(fontSize: 12, color: palette.text3),
        ),
      ),
    );
  }
}
