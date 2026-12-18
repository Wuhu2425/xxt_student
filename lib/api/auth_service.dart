import 'dart:convert';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/foundation.dart';

import '../core/chaoxing_http.dart';

class AuthUser {
  const AuthUser({required this.name, this.uid});
  final String name;
  final String? uid;
}

class QrSession {
  const QrSession({required this.uuid, required this.enc, required this.pngBytes});
  final String uuid;
  final String enc;
  final Uint8List pngBytes;
}

enum QrStatus { waiting, scanned, expired, confirmed, error }

class QrPollResult {
  const QrPollResult({required this.status, this.user, this.message});
  final QrStatus status;
  final AuthUser? user;
  final String? message;
}

class AuthResult {
  const AuthResult({required this.ok, required this.message, this.user});
  final bool ok;
  final String message;
  final AuthUser? user;
}

/// 登录会话服务：扫码登录 + 账密登录 + 登录态校验。
class AuthService {
  AuthService(this.http);

  final ChaoxingHttp http;

  static const String _passportBase = 'https://passport2.chaoxing.com';
  static const String _loginReferer = '$_passportBase/login';
  static const String _ssoVerifyUrl = 'https://sso.chaoxing.com/apis/login/userLogin4Uname.do';
  static const String _aesKey = 'u2oh6Vu^HWe4_AES';

  /// 学习通登录参数加密：AES-128-CBC / PKCS7 / base64（key 与 iv 为固定值）。
  static String encryptField(String plainText) {
    final key = enc.Key.fromUtf8(_aesKey);
    final iv = enc.IV.fromUtf8(_aesKey);
    final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc, padding: 'PKCS7'));
    return encrypter.encrypt(plainText, iv: iv).base64;
  }

  /// 第 1 步：生成二维码会话。
  Future<QrSession> createQrSession() async {
    await http.request('$_passportBase/login');

    final refresh = await http.postForm(
      '$_passportBase/refreshQRCode',
      referer: _loginReferer,
    );
    dynamic json;
    try {
      json = jsonDecode(refresh.text);
    } catch (_) {
      json = null;
    }
    final uuid = json is Map ? json['uuid']?.toString() : null;
    final encStr = json is Map ? json['enc']?.toString() : null;
    if (uuid == null || uuid.isEmpty || encStr == null || encStr.isEmpty) {
      throw AuthException('学习通二维码接口响应缺少 uuid 或 enc');
    }

    final qr = await http.request(
      '$_passportBase/createqr?uuid=${Uri.encodeQueryComponent(uuid)}&fid=-1',
    );
    if (qr.bytes.isEmpty) {
      throw AuthException('学习通二维码图片为空');
    }
    return QrSession(uuid: uuid, enc: encStr, pngBytes: qr.bytes);
  }

  /// 第 2 步：轮询扫码状态。
  Future<QrPollResult> pollQr(QrSession session) async {
    final resp = await http.postForm(
      '$_passportBase/getauthstatus/v2',
      form: {
        'uuid': session.uuid,
        'enc': session.enc,
        'doubleFactorLogin': '0',
        'forbidotherlogin': '0',
      },
      referer: _loginReferer,
    );
    dynamic json;
    try {
      json = jsonDecode(resp.text);
    } catch (_) {
      return const QrPollResult(status: QrStatus.error, message: '解析扫码状态失败');
    }
    if (json is! Map) {
      return const QrPollResult(status: QrStatus.error, message: '解析扫码状态失败');
    }
    if (json['status'] == true) {
      final user = await finalizeLogin();
      if (user != null) {
        return QrPollResult(status: QrStatus.confirmed, user: user);
      }
      return const QrPollResult(status: QrStatus.error, message: '扫码成功但获取登录态失败');
    }
    final type = int.tryParse((json['type'] ?? '').toString());
    switch (type) {
      case 4:
        return const QrPollResult(status: QrStatus.scanned);
      case 6:
      case 7:
        return const QrPollResult(status: QrStatus.expired, message: '二维码已失效');
      default:
        return const QrPollResult(status: QrStatus.waiting);
    }
  }

  /// 扫码确认后建立会话（i.mooc 跳转 + SSO 校验）。
  Future<AuthUser?> finalizeLogin() async {
    try {
      await http.request('http://i.mooc.chaoxing.com/space/index');
    } catch (e) {
      debugPrint('[XXT] finalize i.mooc error: $e');
    }
    return verifySession();
  }

  /// 账密登录。
  Future<AuthResult> loginWithPassword(String uname, String password) async {
    if (uname.trim().isEmpty || password.isEmpty) {
      return const AuthResult(ok: false, message: '请输入账号和密码');
    }
    final resp = await http.postForm(
      '$_passportBase/fanyalogin',
      form: {
        'fid': '-1',
        'uname': encryptField(uname.trim()),
        'password': encryptField(password),
        'refer': 'https%3A%2F%2Fi.chaoxing.com',
        't': 'true',
        'forbidotherlogin': '0',
        'validate': '',
        'doubleFactorLogin': '0',
        'independentId': '0',
      },
    );
    dynamic json;
    try {
      json = jsonDecode(resp.text);
    } catch (_) {
      return const AuthResult(ok: false, message: '登录响应异常，请稍后重试');
    }
    if (json is! Map) {
      return const AuthResult(ok: false, message: '登录响应异常，请稍后重试');
    }
    final ok = json['status'] == true;
    if (!ok) {
      final msg = (json['msg2'] ?? json['msg'] ?? '').toString();
      return AuthResult(
        ok: false,
        message: msg.isNotEmpty ? msg : '登录失败（账号密码错误或需要验证码，建议改用扫码登录）',
      );
    }
    final user = await verifySession();
    if (user == null) {
      return const AuthResult(ok: false, message: '登录成功但获取用户信息失败');
    }
    return AuthResult(ok: true, message: '登录成功', user: user);
  }

  /// 校验当前 Cookie 是否有效，返回用户信息。
  Future<AuthUser?> verifySession() async {
    try {
      final resp = await http.request(_ssoVerifyUrl);
      dynamic json;
      try {
        json = jsonDecode(resp.text);
      } catch (_) {
        return null;
      }
      if (json is! Map) return null;

      final resultVal = json['result'];
      final msg = json['msg'];
      final hasProfile = msg is Map &&
          (msg['name'] != null || msg['uname'] != null || msg['uid'] != null || msg['puid'] != null);
      final resultOk = resultVal == true || resultVal == 'true' || resultVal == 1 || resultVal == '1';
      if (!resultOk && !((resultVal == null || resultVal == '') && hasProfile)) {
        return null;
      }

      String? name;
      String? uid;
      if (msg is Map) {
        name = (msg['name'] ?? msg['uname'] ?? msg['realname'])?.toString();
        uid = (msg['uid'] ?? msg['puid'] ?? msg['id'])?.toString();
      } else if (msg is String) {
        name = msg;
      }
      if (name == null || name.trim().isEmpty) name = '已登录用户';
      return AuthUser(name: name.trim(), uid: uid);
    } catch (e) {
      debugPrint('[XXT] sso verify error: $e');
      return null;
    }
  }

  void logoutLocal() {
    http.jar.clear();
  }
}

class AuthException implements Exception {
  AuthException(this.message);
  final String message;

  @override
  String toString() => message;
}
