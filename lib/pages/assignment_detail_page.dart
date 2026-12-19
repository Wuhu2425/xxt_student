import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/assignment.dart';
import '../models/assignment_detail.dart';
import '../state/assignment_controller.dart';
import '../state/session_controller.dart';
import '../widgets/attachment_tile.dart';
import 'answer_page.dart';
import 'answer_review_page.dart';

/// 独立页面的作业详情（手机等窄屏使用）。
class AssignmentDetailPage extends StatelessWidget {
  const AssignmentDetailPage({super.key, required this.assignment});
  final Assignment assignment;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('作业详情')),
      body: AssignmentDetailView(assignment: assignment),
    );
  }
}

/// 作业详情内容视图（可嵌入桌面端右侧面板）。
class AssignmentDetailView extends StatefulWidget {
  const AssignmentDetailView({super.key, required this.assignment});
  final Assignment assignment;

  @override
  State<AssignmentDetailView> createState() => _AssignmentDetailViewState();
}

class _AssignmentDetailViewState extends State<AssignmentDetailView> {
  AssignmentDetail? _detail;
  bool _loading = true;
  String? _error;
  late Assignment _assignment;

  @override
  void initState() {
    super.initState();
    _assignment = widget.assignment;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant AssignmentDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assignment.id != widget.assignment.id) {
      _assignment = widget.assignment;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await context.read<SessionController>().workService.fetchAssignmentDetail(_assignment);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _buildBody(context);
  }

  Future<void> _openReviewOrModify(BuildContext context, Assignment a, DateTime? deadlineDate) async {
    final pastDeadline = a.isOverdue || (deadlineDate != null && deadlineDate.isBefore(DateTime.now()));
    if (!a.isCompleted || pastDeadline) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AnswerReviewPage(
            assignment: a,
            notice: a.isCompleted
                ? '已过截止时间，当前仅可查看题目与上次作答内容'
                : '已过截止时间，当前仅可查看题目内容',
          ),
        ),
      );
      return;
    }
    // 截止前：尝试进入可编辑作答页；若该作业已批改不可修改，AnswerPage 会自动切换为查看回答
    await _openAnswerPage(context, a);
  }

  Future<void> _openAnswerPage(BuildContext context, Assignment a) async {
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => AnswerPage(assignment: a)),
    );
    if (submitted != true || !mounted) return;

    // 提交成功：刷新列表拿到最新状态（未交 -> 待批阅/已完成），再切到已提交的详情视图
    setState(() {
      _loading = true;
      _error = null;
    });
    final controller = context.read<AssignmentController>();
    try {
      await controller.refresh();
    } catch (_) {}
    if (!mounted) return;
    final updated = controller.findAssignment(a.id);
    // 列表刷新失败时也乐观切换到「待批阅」，保证详情页不再显示未提交状态
    _assignment = updated ?? _assignment.copyWith(status: '待批阅');
    await _load();
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('正在加载作业详情…'),
          ],
        ),
      );
    }
    if (_error != null && _detail == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('重试')),
            ],
          ),
        ),
      );
    }
    final detail = _detail!;
    final theme = Theme.of(context);
    final a = detail.assignment;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
        children: [
          _HeaderCard(assignment: a),
          if (!a.isCompleted && !a.isOverdue) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _openAnswerPage(context, a),
                icon: const Icon(Icons.edit_note),
                label: const Text('作答 / 提交'),
              ),
            ),
          ] else if (a.isCompleted || a.isOverdue) ...[
            Builder(builder: (context) {
              final due = detail.deadlineDate ?? a.dueDate;
              final pastDeadline = a.isOverdue || (due != null && due.isBefore(DateTime.now()));
              final editable = a.isCompleted && !pastDeadline;
              final label = editable ? '修改答案' : (a.isCompleted ? '查看回答' : '查看题目');
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _openReviewOrModify(context, a, due),
                    icon: Icon(editable ? Icons.edit_outlined : Icons.visibility_outlined),
                    label: Text(label),
                  ),
                ),
              );
            }),
          ],
          const SizedBox(height: 12),
          _InfoCard(detail: detail),
          if (detail.note != null) ...[
            const SizedBox(height: 8),
            Text(detail.note!, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 20),
          _SectionTitle(title: '老师附件', count: detail.teacherAttachments.length),
          const SizedBox(height: 8),
          if (detail.teacherAttachments.isEmpty)
            const _EmptyHint(text: '这份作业没有附带文件')
          else
            ...detail.teacherAttachments.map((att) => AttachmentTile(attachment: att)),
          const SizedBox(height: 20),
          _SectionTitle(title: '我的提交', count: detail.submissions.length),
          const SizedBox(height: 8),
          if (detail.submissions.isEmpty)
            const _EmptyHint(text: '暂无提交记录')
          else
            ...detail.submissions.map((s) => _SubmissionCard(record: s)),
        ],
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.assignment});
  final Assignment assignment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = assignment;
    final completed = a.isCompleted;
    final color = completed
        ? Colors.green
        : (a.isOverdue ? theme.colorScheme.error : Colors.orange);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    a.title,
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    a.displayStatus,
                    style: theme.textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.menu_book_outlined, size: 16, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    a.courseName,
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.detail});
  final AssignmentDetail detail;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[];
    if (detail.questionCount != null) rows.add(('题量', '${detail.questionCount} 题'));
    if (detail.fullScore != null) rows.add(('满分', '${_fmtScore(detail.fullScore!)} 分'));
    if (detail.startTime != null || detail.deadline != null) {
      final start = detail.startTime ?? '—';
      final end = detail.deadline ?? '—';
      rows.add(('作答时间', '$start 至 $end'));
    }
    if (detail.score != null) rows.add(('得分', '${_fmtScore(detail.score!)} 分'));

    if (rows.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 76,
                      child: Text(rows[i].$1, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ),
                    Expanded(child: Text(rows[i].$2, style: theme.textTheme.bodyMedium)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _fmtScore(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.count});
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text('$count', style: theme.textTheme.labelSmall),
        ),
      ],
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 18),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    );
  }
}

class _SubmissionCard extends StatelessWidget {
  const _SubmissionCard({required this.record});
  final SubmissionRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.assignment_turned_in_outlined, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Text('第 ${record.times} 次提交', style: theme.textTheme.titleSmall),
                const Spacer(),
                if (record.score != null)
                  Text(
                    '${record.score == record.score!.roundToDouble() ? record.score!.toStringAsFixed(0) : record.score} 分',
                    style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
                  ),
              ],
            ),
            if ((record.summary ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                record.summary!,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 8),
            if (record.attachments.isEmpty)
              Text('未检测到提交的文件', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))
            else
              ...record.attachments.map((att) => AttachmentTile(attachment: att)),
          ],
        ),
      ),
    );
  }
}
