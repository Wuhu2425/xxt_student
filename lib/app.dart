import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'pages/assignment_list_page.dart';
import 'pages/login_page.dart';
import 'state/session_controller.dart';

class XxtApp extends StatelessWidget {
  const XxtApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '学习通作业助手',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1E88E5)),
        useMaterial3: true,
      ),
      home: Consumer<SessionController>(
        builder: (context, session, _) {
          if (session.initializing) {
            return const _SplashPage();
          }
          if (!session.isLoggedIn) {
            return const LoginPage();
          }
          return const AssignmentListPage();
        },
      ),
    );
  }
}

class _SplashPage extends StatelessWidget {
  const _SplashPage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('正在检查登录状态…'),
          ],
        ),
      ),
    );
  }
}
