import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/update_service.dart';
import '../models/assignment.dart';
import '../state/assignment_controller.dart';
import '../state/session_controller.dart';
import '../widgets/assignment_card.dart';
import 'assignment_detail_page.dart';

class AssignmentListPage extends StatefulWidget {
  const AssignmentListPage({super.key});

  @override
  State<AssignmentListPage> createState() => _AssignmentListPageState();
}

class _AssignmentListPageState extends State<AssignmentListPage> with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(length: 3, vsync: this);
  Assignment? _selected;
  bool _checkingUpdate = false;

  /// 每次应用启动只自动检查一次更新。
  static bool _autoUpdateChecked = false;

  static bool get _isDesktopPlatform =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = context.read<AssignmentController>();
      if (controller.assignments.isEmpty && !controller.loading && controller.error == null) {
        controller.refresh();
      }
      _autoCheckUpdateOnce();
    });
  }

  /// 启动后静默检查更新：只有发现新版本才弹窗，失败或已是最新不打扰。
  void _autoCheckUpdateOnce() {
    if (_autoUpdateChecked) return;
    _autoUpdateChecked = true;
    _checkForUpdate(silent: true);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _checkForUpdate({bool silent = false}) async {
    if (_checkingUpdate) return;
    _checkingUpdate = true;
    try {
      if (!silent) {
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const AlertDialog(
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 16),
                Text('正在检查更新…'),
              ],
            ),
          ),
        );
      }

      UpdateCheckResult? result;
      String? error;
      try {
        result = await UpdateService().checkForUpdate();
      } catch (e) {
        error = '$e';
      }
      if (!mounted) return;
      if (!silent) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (error != null) {
        if (silent) return; // 自动检查失败静默忽略
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('检查更新'),
            content: Text(error!),
            actions: [
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
            ],
          ),
        );
        return;
      }

      final current = result!.currentVersion;
      final latest = result.latest;
      if (latest == null) {
        if (silent) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('检查更新'),
            content: Text('当前已是最新版本 v$current'),
            actions: [
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('好的')),
            ],
          ),
        );
        return;
      }

      final downloadAsset = UpdateService.pickAssetForPlatform(latest);
      final downloadLabel = downloadAsset != null ? '立即下载' : '打开发布页';
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('发现新版本 ${latest.tagName}'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前版本：v$current  →  最新版本：v${latest.version}',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                if (latest.notes.trim().isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        latest.notes.trim(),
                        style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(height: 1.45),
                      ),
                    ),
                  )
                else
                  const Text('暂无更新说明'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('稍后再说')),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: Icon(downloadAsset != null ? Icons.download_outlined : Icons.open_in_browser),
              label: Text(downloadLabel),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;

      final downloadUrl = UpdateService.resolveDownloadUrl(latest);
      final uri = Uri.tryParse(downloadUrl);
      if (uri == null) return;
      try {
        final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('无法打开浏览器，请手动访问：$downloadUrl')),
          );
        } else if (mounted && downloadAsset == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('当前平台暂无直接安装包，已打开发布页面')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('打开链接失败：$e')));
        }
      }
    } finally {
      _checkingUpdate = false;
    }
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('退出后将清除本机保存的登录会话，确定退出吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('退出')),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() => _selected = null);
      context.read<AssignmentController>().reset();
      await context.read<SessionController>().logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final controller = context.watch<AssignmentController>();

    return LayoutBuilder(builder: (context, constraints) {
      final wide = _isDesktopPlatform && constraints.maxWidth >= 720;
      if (!wide) {
        return _buildListScaffold(context, session, controller, onTap: (a) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => AssignmentDetailPage(assignment: a)),
          );
        });
      }

      final selected = _selected;
      if (selected == null) {
        return _buildListScaffold(context, session, controller, onTap: (a) {
          setState(() => _selected = a);
        });
      }

      // 桌面端主从布局：左侧列表收窄，右侧弹出作业详情
      final listWidth = (constraints.maxWidth * 0.38).clamp(320.0, 460.0);
      return Scaffold(
        body: Row(
          children: [
            SizedBox(
              width: listWidth,
              child: _buildListScaffold(context, session, controller, onTap: (a) {
                setState(() => _selected = a);
              }),
            ),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(
              child: Column(
                children: [
                  _DetailPaneHeader(
                    assignment: selected,
                    onClose: () => setState(() => _selected = null),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: AssignmentDetailView(
                      key: ValueKey(selected.id),
                      assignment: selected,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildListScaffold(
    BuildContext context,
    SessionController session,
    AssignmentController controller, {
    required ValueChanged<Assignment> onTap,
  }) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('我的作业'),
            if (session.user != null && session.user!.name.isNotEmpty)
              Text(
                [
                  session.user!.name,
                  if (controller.semester != null) controller.semester!.label,
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        actions: [
          _CourseFilterButton(controller: controller),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              if (v == 'check_update') {
                _checkForUpdate();
              } else if (v == 'logout') {
                _confirmLogout();
              }
            },
            itemBuilder: (ctx) => const [
              PopupMenuItem(
                value: 'check_update',
                child: Row(children: [Icon(Icons.system_update_alt), SizedBox(width: 8), Text('检查更新')]),
              ),
              PopupMenuItem(value: 'logout', child: Row(children: [Icon(Icons.logout), SizedBox(width: 8), Text('退出登录')])),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: TabBar(
            controller: _tabController,
            labelPadding: const EdgeInsets.symmetric(horizontal: 6),
            tabs: [
              Tab(text: '未完成 (${controller.pending.length})'),
              Tab(text: '超时 (${controller.overdue.length})'),
              Tab(text: '已完成 (${controller.completed.length})'),
            ],
          ),
        ),
      ),
      body: _buildBody(context, controller, onTap),
    );
  }

  Widget _buildBody(BuildContext context, AssignmentController controller, ValueChanged<Assignment> onTap) {
    if (controller.loading && controller.assignments.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (controller.error != null && controller.assignments.isEmpty) {
      return _ErrorView(message: controller.error!, onRetry: controller.refresh);
    }
    return Column(
      children: [
        if (controller.courseErrors.isNotEmpty)
          MaterialBanner(
            content: Text('部分课程加载失败：${controller.courseErrors.length} 门课（可下拉刷新重试）'),
            actions: [
              TextButton(
                onPressed: () => controller.refresh(),
                child: const Text('重试'),
              ),
            ],
          ),
        if (controller.enriching)
          const Column(
            children: [
              LinearProgressIndicator(minHeight: 2),
              Padding(
                padding: EdgeInsets.symmetric(vertical: 3),
                child: Text('正在筛选本学期的作业…', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _AssignmentList(
                items: controller.pending,
                emptyText: '暂无未完成作业 🎉',
                onRefresh: controller.refresh,
                onTap: onTap,
              ),
              _AssignmentList(
                items: controller.overdue,
                emptyText: '没有超时的作业',
                onRefresh: controller.refresh,
                onTap: onTap,
              ),
              _AssignmentList(
                items: controller.completed,
                emptyText: '暂无已完成作业',
                onRefresh: controller.refresh,
                onTap: onTap,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 桌面端右侧详情面板的顶部栏（作业标题 + 关闭按钮）。
class _DetailPaneHeader extends StatelessWidget {
  const _DetailPaneHeader({required this.assignment, required this.onClose});
  final Assignment assignment;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    assignment.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    assignment.courseName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '关闭详情',
              icon: const Icon(Icons.close),
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

class _CourseFilterButton extends StatelessWidget {
  const _CourseFilterButton({required this.controller});
  final AssignmentController controller;

  /// 全部课程的哨兵值：PopupMenuButton 的 null 会被当作取消而不触发 onSelected。
  static const String _allCoursesValue = '__all__';

  @override
  Widget build(BuildContext context) {
    final courses = controller.coursesWithAssignments;
    if (courses.isEmpty) return const SizedBox.shrink();
    final selected = controller.selectedCourseId;
    final label = selected == null
        ? '全部课程'
        : (courses.where((c) => c.id == selected).map((c) => c.name).firstOrNull ?? '全部课程');

    return PopupMenuButton<String>(
      tooltip: '筛选课程',
      onSelected: (v) => controller.selectCourse(v == _allCoursesValue ? null : v),
      itemBuilder: (ctx) => [
        PopupMenuItem<String>(
          value: _allCoursesValue,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected == null)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(Icons.check, size: 16),
                ),
              const Text('全部课程'),
            ],
          ),
        ),
        ...courses.map((c) => PopupMenuItem<String>(
              value: c.id,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (c.id == selected)
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Icon(Icons.check, size: 16),
                    ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Text(c.name, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            )),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.filter_list, size: 20),
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: Text(label, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium),
            ),
            const Icon(Icons.arrow_drop_down, size: 20),
          ],
        ),
      ),
    );
  }
}

class _AssignmentList extends StatelessWidget {
  const _AssignmentList({
    required this.items,
    required this.emptyText,
    required this.onRefresh,
    required this.onTap,
  });

  final List<Assignment> items;
  final String emptyText;
  final Future<void> Function() onRefresh;
  final ValueChanged<Assignment> onTap;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: items.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.45,
                  child: Center(
                    child: Text(emptyText, style: Theme.of(context).textTheme.bodyLarge),
                  ),
                ),
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final a = items[i];
                return AssignmentCard(
                  assignment: a,
                  onTap: () => onTap(a),
                );
              },
            ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('重试')),
          ],
        ),
      ),
    );
  }
}

String formatDue(Assignment a) {
  final d = a.dueDate;
  if (d != null) {
    return '截止 ${DateFormat('yyyy-MM-dd HH:mm').format(d)}';
  }
  return a.deadlineText ?? '';
}
