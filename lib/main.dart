import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'core/chaoxing_http.dart';
import 'core/session_store.dart';
import 'state/assignment_controller.dart';
import 'state/session_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final store = await SessionStore.create();
  final http = ChaoxingHttp();
  final session = SessionController(http: http, store: store);
  final assignments = AssignmentController(session);

  // 启动后异步恢复本地会话
  session.init();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SessionController>.value(value: session),
        ChangeNotifierProvider<AssignmentController>.value(value: assignments),
      ],
      child: const XxtApp(),
    ),
  );
}
