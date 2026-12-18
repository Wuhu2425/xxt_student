import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../api/auth_service.dart';
import '../api/course_service.dart';
import '../api/download_service.dart';
import '../api/work_service.dart';
import '../core/chaoxing_http.dart';
import '../core/session_store.dart';

/// 登录态与会话控制器。
class SessionController extends ChangeNotifier {
  SessionController({
    required this.http,
    required this.store,
    DownloadService? downloadService,
  }) {
    auth = AuthService(http);
    courseService = CourseService(http);
    workService = WorkService(
      http,
      timeCacheFile: File(p.join(store.file.parent.path, 'work_times.json')),
    );
    this.downloadService = downloadService ?? DownloadService(http);
  }

  final ChaoxingHttp http;
  final SessionStore store;
  late final AuthService auth;
  late final CourseService courseService;
  late final WorkService workService;
  late final DownloadService downloadService;

  AuthUser? _user;
  bool _initializing = true;
  String? _error;

  AuthUser? get user => _user;
  bool get isLoggedIn => _user != null;
  bool get initializing => _initializing;
  String? get error => _error;

  /// 启动时恢复本地会话并校验登录态。
  Future<void> init() async {
    _initializing = true;
    notifyListeners();
    try {
      final jar = await store.loadCookieJar();
      http.jar.copyFrom(jar);
      if (jar.cookies.isNotEmpty) {
        final user = await auth.verifySession();
        if (user != null) {
          _user = user;
        } else {
          // Cookie 已失效，清理本地会话
          http.jar.clear();
          await store.clear();
        }
      }
    } catch (_) {
      // 离线或校验失败时不阻塞进入登录页
    }
    _initializing = false;
    notifyListeners();
  }

  Future<AuthResult> loginWithPassword(String uname, String password) async {
    _error = null;
    final result = await auth.loginWithPassword(uname, password);
    if (result.ok && result.user != null) {
      await _onLoggedIn(result.user!);
    } else {
      _error = result.message;
      notifyListeners();
    }
    return result;
  }

  /// 扫码确认后调用。
  Future<void> onQrConfirmed(AuthUser user) async {
    await _onLoggedIn(user);
  }

  Future<void> _onLoggedIn(AuthUser user) async {
    _user = user;
    _error = null;
    await store.save(jar: http.jar, userName: user.name, uid: user.uid);
    notifyListeners();
  }

  Future<void> logout() async {
    auth.logoutLocal();
    await store.clear();
    _user = null;
    _error = null;
    notifyListeners();
  }
}
