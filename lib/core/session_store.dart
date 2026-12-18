import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'cookie_jar.dart';

/// 本地会话持久化：cookie + 用户信息。
class SessionStore {
  SessionStore(this.file);

  final File file;

  static Future<SessionStore> create() async {
    final dir = await getApplicationSupportDirectory();
    final file = File(p.join(dir.path, 'session.json'));
    return SessionStore(file);
  }

  Future<Map<String, dynamic>> read() async {
    try {
      if (!await file.exists()) return {};
      final text = await file.readAsString();
      final data = jsonDecode(text);
      if (data is Map) return Map<String, dynamic>.from(data);
    } catch (_) {
      // 损坏的会话文件直接忽略
    }
    return {};
  }

  Future<CookieJar> loadCookieJar() async {
    final data = await read();
    return CookieJar.fromJson(data['cookies']);
  }

  Future<String?> loadUserName() async {
    final data = await read();
    return data['userName'] as String?;
  }

  Future<void> save({
    required CookieJar jar,
    required String userName,
    String? uid,
  }) async {
    await file.parent.create(recursive: true);
    final data = {
      'cookies': jar.toJson(),
      'userName': userName,
      'uid': uid,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    await file.writeAsString(jsonEncode(data));
  }

  Future<void> clear() async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
