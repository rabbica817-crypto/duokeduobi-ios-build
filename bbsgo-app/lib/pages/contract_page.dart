import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../api/api_exception.dart';
import '../api/contract_api.dart';
import '../models/contract.dart';
import '../services/browser_launcher.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/state_views.dart';

/// 内部保密协议：待签列表 + 我的签署记录。
///
/// 数据全部来自正式服 `/contract-api`（测试包也直连正式服），
/// App 不缓存协议正文，也不在本地保存身份证号。
class ContractPage extends StatefulWidget {
  const ContractPage({super.key});

  /// 本次 App 运行是否已经弹过首页提醒。
  /// 用 static 而不是每个页面实例一份：首页重建、切分区都不该重复弹。
  static bool promptShown = false;

  @override
  State<ContractPage> createState() => _ContractPageState();
}

class _ContractPageState extends State<ContractPage> {
  ContractBootstrap? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ContractApi.bootstrap();
      if (!mounted) return;
      setState(() {
        _data = data;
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
        _error = '保密协议加载失败，请检查网络后重试';
        _loading = false;
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openSign(ContractTemplate template) async {
    final data = _data;
    if (data == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ContractSignPage(
          template: template,
          hasEmail: data.hasEmail,
          emailMasked: data.emailMasked,
        ),
      ),
    );
    if (changed == true) await reload();
  }

  Future<void> _openPdf(String signId) async {
    try {
      final url = await ContractApi.pdfTicket(signId);
      if (url.isEmpty) {
        _toast('暂时无法获取 PDF，请稍后重试');
        return;
      }
      final opened = await BrowserLauncher.open(url);
      if (!opened && mounted) _toast('链接已复制，请粘贴到浏览器打开');
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('PDF 打开失败，请稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AppScaffold(
      appBar: AppBar(
        title: const Text('保密协议'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
        actions: [
          IconButton(
            onPressed: reload,
            icon: const Icon(Icons.refresh_rounded, size: 21),
            tooltip: '刷新',
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(top: false, child: _buildBody(palette)),
    );
  }

  Widget _buildBody(AppPalette palette) {
    if (_loading) return const LoadingRow(text: '正在获取协议状态');
    if (_error != null) return ErrorState(message: _error!, onRetry: reload);

    final data = _data ?? ContractBootstrap.empty;
    if (!data.enabled) {
      return const EmptyState(
        title: '保密协议暂未开放',
        description: '开放后，如果你在签署名单内，首页会提醒你签署。',
      );
    }
    if (!data.isMember) {
      return const EmptyState(
        title: '你不在本期签署名单',
        description: '本期签署对象为参与 8.8.8 版本测试的用户。如需参与，请联系管理员。',
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        _InfoCard(data: data),
        const SizedBox(height: 14),
        if (data.pending.isNotEmpty) ...[
          _SectionTitle(text: '待签署（${data.pending.length}）'),
          for (final template in data.pending) ...[
            _PendingCard(
              template: template,
              onSign: () => _openSign(template),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 4),
        ] else
          _DoneBanner(),
        if (data.signed.isNotEmpty) ...[
          const SizedBox(height: 18),
          _SectionTitle(text: '我的签署记录'),
          for (final item in data.signed) ...[
            _SignedCard(item: item, onOpen: () => _openPdf(item.id)),
            const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.text2),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.data});

  final ContractBootstrap data;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  data.nickname.isEmpty ? '保密协议' : '${data.nickname} · 保密协议',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: palette.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '本期协议只面向参与 8.8.8 版本测试的内部用户。签署后会生成带手写签名的 PDF 作为留证。',
            style: TextStyle(fontSize: 12.5, height: 1.6, color: palette.text3),
          ),
          const SizedBox(height: 10),
          Text(
            data.hasEmail
                ? '验证码发送至绑定邮箱：${data.emailMasked}'
                : '你的账号未绑定邮箱，签署时需填写一个接收验证码的邮箱。',
            style: TextStyle(fontSize: 12.5, color: palette.text2),
          ),
        ],
      ),
    );
  }
}

class _PendingCard extends StatelessWidget {
  const _PendingCard({required this.template, required this.onSign});

  final ContractTemplate template;
  final VoidCallback onSign;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            template.title,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.text),
          ),
          const SizedBox(height: 4),
          Text(
            '版本 v${template.version}'
            '${template.requireResign ? ' · 已签过旧版本也需要重新签署' : ''}',
            style: TextStyle(fontSize: 12, color: palette.text3),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onSign,
              child: const Text('去签署'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DoneBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        '当前没有待签署的协议。',
        style: TextStyle(fontSize: 13.5, color: palette.text2),
      ),
    );
  }
}

class _SignedCard extends StatelessWidget {
  const _SignedCard({required this.item, required this.onOpen});

  final ContractSignatureInfo item;
  final VoidCallback onOpen;

  String get _time {
    if (item.signedAt <= 0) return '—';
    final d = DateTime.fromMillisecondsSinceEpoch(item.signedAt);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final statusColor = item.rejected
        ? const Color(0xFFC0392B)
        : (item.status == 'approved' ? const Color(0xFF1A7F4B) : palette.text2);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.templateTitle,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: palette.text),
                ),
              ),
              Text('v${item.templateVersion}', style: TextStyle(fontSize: 12, color: palette.text3)),
            ],
          ),
          const SizedBox(height: 6),
          Text('签署时间：$_time', style: TextStyle(fontSize: 12, color: palette.text3)),
          const SizedBox(height: 2),
          Text(item.statusText, style: TextStyle(fontSize: 12, color: statusColor)),
          if (item.rejected && item.reviewNote.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('驳回原因：${item.reviewNote}', style: const TextStyle(fontSize: 12, color: Color(0xFFC0392B))),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              TextButton(onPressed: onOpen, child: const Text('查看 PDF')),
            ],
          ),
        ],
      ),
    );
  }
}

/* ---------------- 签署页 ---------------- */

class ContractSignPage extends StatefulWidget {
  const ContractSignPage({
    super.key,
    required this.template,
    required this.hasEmail,
    required this.emailMasked,
  });

  final ContractTemplate template;
  final bool hasEmail;
  final String emailMasked;

  @override
  State<ContractSignPage> createState() => _ContractSignPageState();
}

class _ContractSignPageState extends State<ContractSignPage> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _idCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _codeCtrl = TextEditingController();

  /// 全屏签名页确认后保存的 PNG；提交时随协议一起上传。
  Uint8List? _signaturePng;
  bool _agreed = false;
  bool _sending = false;
  bool _submitting = false;
  int _countdown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _nameCtrl.dispose();
    _idCtrl.dispose();
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  bool _validId(String id) {
    if (!RegExp(r'^\d{17}[\dX]$').hasMatch(id)) return false;
    const weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2];
    const codes = ['1', '0', 'X', '9', '8', '7', '6', '5', '4', '3', '2'];
    var sum = 0;
    for (var i = 0; i < 17; i++) {
      sum += int.parse(id[i]) * weights[i];
    }
    return codes[sum % 11] == id[17];
  }

  bool _validEmail(String email) {
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email);
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _countdown = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_countdown <= 1) {
        timer.cancel();
        setState(() => _countdown = 0);
      } else {
        setState(() => _countdown -= 1);
      }
    });
  }

  Future<void> _sendCode() async {
    if (_sending || _countdown > 0) return;
    final email = _emailCtrl.text.trim();
    if (!widget.hasEmail && !_validEmail(email)) {
      _toast('请填写正确的接收邮箱');
      return;
    }
    setState(() => _sending = true);
    try {
      final r = await ContractApi.sendCode(email: email);
      if (!mounted) return;
      _toast('验证码已发送至 ${r.emailMasked}');
      _startCountdown();
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('验证码发送失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _openSignaturePad() async {
    final bytes = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => const SignaturePadPage(),
      ),
    );
    if (bytes != null && mounted) {
      setState(() => _signaturePng = bytes);
      _toast('签名已保存，提交时一并上传');
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final name = _nameCtrl.text.trim();
    if (name.length < 2) {
      _toast('请填写真实姓名');
      return;
    }
    final id = _idCtrl.text.trim().toUpperCase();
    if (!_validId(id)) {
      _toast('身份证号格式不正确，请核对后重试');
      return;
    }
    final email = _emailCtrl.text.trim();
    if (!widget.hasEmail && !_validEmail(email)) {
      _toast('请填写正确的接收邮箱');
      return;
    }
    final code = _codeCtrl.text.trim();
    if (code.length < 4) {
      _toast('请填写邮箱验证码');
      return;
    }
    if (!_agreed) {
      _toast('请先阅读协议并勾选同意');
      return;
    }
    if (_signaturePng == null) {
      _toast('请先点击「手写签名」完成签名');
      return;
    }

    setState(() => _submitting = true);
    try {
      final result = await ContractApi.sign(
        templateId: widget.template.id,
        name: name,
        idNumber: id,
        email: email,
        code: code,
        signaturePng: base64Encode(_signaturePng!),
      );
      if (!mounted) return;
      await _showDone(result.pdfUrl, result.verifyCode);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('提交失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _showDone(String pdfUrl, String verifyCode) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('签署完成'),
        content: Text(
          '协议已签署并生成 PDF 留证。\n\n验签码：$verifyCode\n\n可随时在「保密协议」页面查看 PDF。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              if (pdfUrl.isNotEmpty) BrowserLauncher.open(pdfUrl);
            },
            child: const Text('查看 PDF'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return AppScaffold(
      fullWidth: true,
      appBar: AppBar(
        title: const Text('签署保密协议'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.template.title,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.text),
                  ),
                  const SizedBox(height: 2),
                  Text('版本 v${widget.template.version}', style: TextStyle(fontSize: 12, color: palette.text3)),
                  const SizedBox(height: 12),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 320),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.surface2,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: palette.line),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        widget.template.body,
                        style: TextStyle(fontSize: 13, height: 1.75, color: palette.text),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Checkbox(
                        value: _agreed,
                        onChanged: (v) => setState(() => _agreed = v == true),
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _agreed = !_agreed),
                          child: Text(
                            '我已阅读并同意上述协议',
                            style: TextStyle(fontSize: 13, color: palette.text2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('签署人信息', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: palette.text)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: _decoration('真实姓名'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _idCtrl,
                    keyboardType: TextInputType.text,
                    maxLength: 18,
                    textInputAction: TextInputAction.next,
                    decoration: _decoration('身份证号（仅用于核验，加密上传）').copyWith(counterText: ''),
                  ),
                  const SizedBox(height: 10),
                  if (widget.hasEmail)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: palette.surface2,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '验证码将发送到绑定邮箱：${widget.emailMasked}',
                        style: TextStyle(fontSize: 12.5, color: palette.text2),
                      ),
                    )
                  else
                    TextField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: _decoration('接收验证码的邮箱（账号未绑定邮箱）'),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codeCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          textInputAction: TextInputAction.done,
                          decoration: _decoration('邮箱验证码').copyWith(counterText: ''),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton(
                          onPressed: (_sending || _countdown > 0) ? null : _sendCode,
                          child: Text(
                            _countdown > 0 ? '${_countdown}s' : (_sending ? '发送中' : '获取验证码'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '手写签名',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: palette.text),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _signaturePng == null
                        ? '点击下方按钮进入全屏签名，确认后保存；提交协议时一起上传。'
                        : '签名已保存，提交时随协议一起上传。',
                    style: TextStyle(fontSize: 12, color: palette.text3),
                  ),
                  const SizedBox(height: 12),
                  if (_signaturePng != null) ...[
                    Container(
                      height: 150,
                      width: double.infinity,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: palette.line),
                      ),
                      child: Image.memory(_signaturePng!, fit: BoxFit.contain),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: OutlinedButton(
                            onPressed: _openSignaturePad,
                            child: Text(_signaturePng == null ? '手写签名' : '重新签名'),
                          ),
                        ),
                      ),
                      if (_signaturePng != null) ...[
                        const SizedBox(width: 10),
                        TextButton(
                          onPressed: () => setState(() => _signaturePng = null),
                          child: const Text('清除'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 50,
              child: FilledButton(
                onPressed: _submitting ? null : _submit,
                child: Text(_submitting ? '提交中…' : '提交签署'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _decoration(String label) {
    final palette = AppPalette.of(context);
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: palette.surface2,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.primary),
      ),
    );
  }
}

/// 全屏手写签名页：确认后把签名截成 PNG 返回给签署页。
class SignaturePadPage extends StatefulWidget {
  const SignaturePadPage({super.key});

  @override
  State<SignaturePadPage> createState() => _SignaturePadPageState();
}

class _SignaturePadPageState extends State<SignaturePadPage> {
  final GlobalKey _canvasKey = GlobalKey();
  final List<List<Offset>> _strokes = <List<Offset>>[];
  bool _saving = false;

  bool get _hasInk {
    var points = 0;
    for (final stroke in _strokes) {
      points += stroke.length;
    }
    return points >= 6;
  }

  Future<void> _confirm() async {
    if (_saving) return;
    if (!_hasInk) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先手写签名')));
      return;
    }
    setState(() => _saving = true);
    try {
      final ctx = _canvasKey.currentContext;
      final boundary = ctx?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('canvas');
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('png');
      if (!mounted) return;
      Navigator.of(context).pop<Uint8List>(data.buffer.asUint8List());
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('签名读取失败，请重写')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.bg,
      appBar: AppBar(
        title: const Text('手写签名'),
        leadingWidth: 64,
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        actions: [
          TextButton(
            onPressed: () => setState(() => _strokes.clear()),
            child: const Text('清除'),
          ),
          TextButton(
            onPressed: _saving ? null : _confirm,
            child: Text(_saving ? '保存中' : '确认'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(12),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: palette.line),
                ),
                child: RepaintBoundary(
                  key: _canvasKey,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (details) => setState(() => _strokes.add(<Offset>[details.localPosition])),
                    onPanUpdate: (details) {
                      if (_strokes.isEmpty) return;
                      setState(() => _strokes.last.add(details.localPosition));
                    },
                    child: CustomPaint(
                      painter: _SignaturePainter(_strokes),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                '请在空白区域内签名。确认后保存签名图片，提交协议时一起上传。',
                style: TextStyle(fontSize: 12, color: palette.text3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.strokes);

  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF111111)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        canvas.drawCircle(stroke.first, 1.3, paint..style = PaintingStyle.fill);
        paint.style = PaintingStyle.stroke;
        continue;
      }
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (var i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].dx, stroke[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}
