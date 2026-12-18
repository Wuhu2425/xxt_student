import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/auth_service.dart';
import '../state/session_controller.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  const SizedBox(height: 36),
                  Icon(Icons.school_outlined, size: 56, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 8),
                  Text('学习通作业助手', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text(
                    '仅用于访问你自己的学习通账号',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 20),
                  const TabBar(
                    tabs: [
                      Tab(icon: Icon(Icons.qr_code_2), text: '扫码登录'),
                      Tab(icon: Icon(Icons.password), text: '账号密码'),
                    ],
                  ),
                  const Expanded(
                    child: TabBarView(
                      children: [
                        _QrLoginTab(),
                        _PasswordLoginTab(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QrLoginTab extends StatefulWidget {
  const _QrLoginTab();

  @override
  State<_QrLoginTab> createState() => _QrLoginTabState();
}

class _QrLoginTabState extends State<_QrLoginTab> {
  QrSession? _session;
  Uint8List? _qrBytes;
  String _status = '正在生成二维码…';
  bool _loading = true;
  bool _expired = false;
  bool _polling = false;
  bool _confirmed = false;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    _timer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
      _expired = false;
      _confirmed = false;
      _status = '正在生成二维码…';
      _qrBytes = null;
      _session = null;
    });
    try {
      final session = await context.read<SessionController>().auth.createQrSession();
      if (!mounted) return;
      setState(() {
        _session = session;
        _qrBytes = session.pngBytes;
        _loading = false;
        _status = '请使用学习通 App 扫码';
      });
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '二维码获取失败：$e';
      });
    }
  }

  Future<void> _poll() async {
    final session = _session;
    if (session == null || _polling || _confirmed) return;
    _polling = true;
    try {
      final result = await context.read<SessionController>().auth.pollQr(session);
      if (!mounted) return;
      switch (result.status) {
        case QrStatus.waiting:
          break;
        case QrStatus.scanned:
          setState(() => _status = '已扫码，请在手机上确认登录');
          break;
        case QrStatus.expired:
          _timer?.cancel();
          setState(() {
            _expired = true;
            _status = '二维码已失效，请点击刷新';
          });
          break;
        case QrStatus.error:
          _timer?.cancel();
          setState(() => _error = result.message ?? '扫码登录失败');
          break;
        case QrStatus.confirmed:
          _timer?.cancel();
          final user = result.user;
          if (user != null) {
            setState(() {
              _confirmed = true;
              _status = '登录成功';
            });
            await context.read<SessionController>().onQrConfirmed(user);
          }
          break;
      }
    } catch (e) {
      if (!mounted) return;
      _timer?.cancel();
      setState(() => _error = '轮询失败：$e');
    } finally {
      _polling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          const SizedBox(height: 16),
          Container(
            width: 240,
            height: 240,
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(12),
              color: Colors.white,
            ),
            alignment: Alignment.center,
            child: _loading
                ? const CircularProgressIndicator()
                : (_qrBytes != null
                    ? Opacity(
                        opacity: _expired ? 0.25 : 1,
                        child: Image.memory(_qrBytes!, width: 220, height: 220, gaplessPlayback: true),
                      )
                    : const Icon(Icons.qr_code_2, size: 96, color: Colors.grey)),
          ),
          const SizedBox(height: 16),
          Text(_status, style: theme.textTheme.bodyMedium),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error), textAlign: TextAlign.center),
          ],
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: (_loading || _session == null || _expired || _error != null) ? _start : null,
            icon: const Icon(Icons.refresh),
            label: Text(_expired || _error != null ? '刷新二维码' : '重新生成'),
          ),
          const SizedBox(height: 4),
          Text(
            '打开学习通 App → 首页右上角「扫一扫」',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _PasswordLoginTab extends StatefulWidget {
  const _PasswordLoginTab();

  @override
  State<_PasswordLoginTab> createState() => _PasswordLoginTabState();
}

class _PasswordLoginTabState extends State<_PasswordLoginTab> {
  final _accountCtl = TextEditingController();
  final _passwordCtl = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _accountCtl.dispose();
    _passwordCtl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await context
          .read<SessionController>()
          .loginWithPassword(_accountCtl.text.trim(), _passwordCtl.text);
      if (!mounted) return;
      if (!result.ok) {
        setState(() => _error = result.message);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '登录失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          TextField(
            controller: _accountCtl,
            enabled: !_busy,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '手机号 / 账号',
              prefixIcon: Icon(Icons.person_outline),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _passwordCtl,
            enabled: !_busy,
            obscureText: _obscure,
            onSubmitted: (_) => _busy ? null : _submit(),
            decoration: InputDecoration(
              labelText: '密码',
              prefixIcon: const Icon(Icons.lock_outline),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
              ),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('登录'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error), textAlign: TextAlign.center),
          ],
          const SizedBox(height: 16),
          Text(
            '账号密码仅用于本机登录学习通，不会上传到任何第三方服务器。若提示需要验证码，请改用扫码登录。',
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
