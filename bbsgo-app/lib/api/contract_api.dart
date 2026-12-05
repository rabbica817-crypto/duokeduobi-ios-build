import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../models/contract.dart';
import '../models/json.dart';
import 'client.dart';
import 'config.dart';

/// 内部保密协议（`/contract-api/*`，走 serviceBase）。
///
/// 测试包也直接连正式服：合同数据只存在正式存储里，测试服重置不会丢证据。
/// 所以和 [FriendApi] 一样，所有请求都带 `formal: true`，绕过 `/ts-api` 前缀。
class ContractApi {
  static final ApiClient _client = ApiClient(ApiConfig.serviceBase);

  static Future<dynamic> _get(String path, {Map<String, dynamic>? query}) =>
      _client.get(path, query: query, formal: true);

  static Future<dynamic> _post(String path, Map<String, dynamic> body) =>
      _client.postJson(path, body, formal: true);

  /// 启动数据：开关、是否在名单、待签模板、已签记录。
  static Future<ContractBootstrap> bootstrap() async {
    final data = await _get('/contract-api/bootstrap');
    if (data is! Map<String, dynamic>) return ContractBootstrap.empty;
    return ContractBootstrap.fromJson(data);
  }

  /// 发送邮箱验证码。已绑定论坛邮箱时服务端只用绑定邮箱，[email] 会被忽略。
  static Future<({bool sent, String emailMasked})> sendCode({String email = ''}) async {
    final data = jMap(await _post('/contract-api/send-code', {
      if (email.trim().isNotEmpty) 'email': email.trim(),
    }));
    return (sent: jBool(data['sent']), emailMasked: jString(data['emailMasked']));
  }

  /// 提交签署。
  ///
  /// [idNumber] 只在本机加密后上传，服务端拿到的是 RSA 密文；
  /// [signaturePng] 是手写签名 PNG 的 base64（不含 data: 前缀）。
  static Future<({String pdfUrl, String verifyCode})> sign({
    required String templateId,
    required String name,
    required String idNumber,
    required String email,
    required String code,
    required String signaturePng,
  }) async {
    final data = jMap(await _post('/contract-api/sign', {
      'templateId': templateId,
      'name': name.trim(),
      'idCipher': ContractCrypto.encryptId(idNumber),
      'email': email.trim(),
      'code': code.trim(),
      'sigBase64': signaturePng,
    }));
    return (pdfUrl: jString(data['pdfUrl']), verifyCode: jString(data['verifyCode']));
  }

  /// 换取一次性 PDF 地址（5 分钟有效），交给系统浏览器打开。
  static Future<String> pdfTicket(String signId) async {
    final data = jMap(await _post('/contract-api/pdf-ticket', {'signId': signId}));
    return jString(data['url']);
  }
}

/// 身份证号加密。
///
/// 补丁不能加新 pub 包，所以用 Dart 自带 BigInt 做 2048 位 RSA 模幂。
/// 公钥对固定在服务端 data/contracts-rsa.pem 对应的密钥上；换密钥必须发新补丁。
///
/// 明文块（256 字节）：
///   [0]      身份证号字节长度
///   [1..n]   身份证号 UTF-8
///   其余     安全随机填充（让同一身份证号每次密文都不同）
class ContractCrypto {
  ContractCrypto._();

  static const String _nHex =
      'c85fd2e5c51adb2a2b02db91137a7473815dc023c51d9b86ceafc27c3d7411c6'
      'bbb609567a9561f4b54d4a89a8afde97f95e1006ce9f87f274147e9b614920d1'
      'afa74c7c00a1804895b91bc316e275054c7b2ee3c09dc04c7e0b4755910dcbf5'
      'd1b3dfffa483eeb7990f086c92e37761da1e45ee6030b2d47243ed5460c4529c'
      'a91c2436ed0e2229233fefa2d1f9e6feb262dffeabc340496dcbbd27276f4d21'
      'ff003c4f2a2607baed2af6f8c7f7796a9137ce40d4a40af3d71b86a267e6f96f'
      '5d515df259010b070cda49b50957e76d79b9abf73ba0e2db21c77a86367e559f'
      '1016f3e9202215a55faf7c433a0199c47c8d3be8ee375be5525e7e2ab05f40cf';

  static const int _keyBytes = 256;

  static String encryptId(String id) {
    final text = id.trim().toUpperCase();
    final idBytes = utf8.encode(text);
    if (idBytes.isEmpty || idBytes.length > 40) {
      throw FormatException('身份证号长度不正确');
    }
    final payload = Uint8List(_keyBytes);
    payload[0] = idBytes.length;
    payload.setRange(1, 1 + idBytes.length, idBytes);
    final rnd = Random.secure();
    for (var i = 1 + idBytes.length; i < _keyBytes; i++) {
      payload[i] = rnd.nextInt(256);
    }

    final n = BigInt.parse(_nHex, radix: 16);
    final e = BigInt.from(65537);
    final message = _bytesToBigInt(payload);
    final encrypted = message.modPow(e, n);
    return base64Encode(_bigIntToBytes(encrypted, _keyBytes));
  }

  static BigInt _bytesToBigInt(Uint8List bytes) {
    var value = BigInt.zero;
    for (final b in bytes) {
      value = (value << 8) | BigInt.from(b);
    }
    return value;
  }

  static Uint8List _bigIntToBytes(BigInt value, int length) {
    final out = Uint8List(length);
    var v = value;
    final mask = BigInt.from(0xff);
    for (var i = length - 1; i >= 0; i--) {
      out[i] = (v & mask).toInt();
      v = v >> 8;
    }
    return out;
  }
}
