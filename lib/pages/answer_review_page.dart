import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/answer_review.dart';
import '../models/assignment.dart';
import '../state/session_controller.dart';
import '../widgets/attachment_tile.dart';
import '../widgets/html_content.dart';

/// 查看回答 / 查看题目（只读）。
class AnswerReviewPage extends StatefulWidget {
  const AnswerReviewPage({super.key, required this.assignment, this.notice});

  final Assignment assignment;
  final String? notice;

  @override
  State<AnswerReviewPage> createState() => _AnswerReviewPageState();
}

class _AnswerReviewPageState extends State<AnswerReviewPage> {
  AnswerReviewData? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await context.read<SessionController>().workService.fetchAnswerReview(widget.assignment);
      if (!mounted) return;
      setState(() {
        _data = data;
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
    return Scaffold(
      appBar: AppBar(title: const Text('查看回答')),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('正在加载作答记录…'),
          ],
        ),
      );
    }
    if (_error != null) {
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
    final data = _data!;
    final theme = Theme.of(context);
    final notice = widget.notice ?? data.notice;

    return SelectionArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.assignment.title,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      data.assignment.courseName,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    if (notice != null && notice.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline, size: 16, color: theme.colorScheme.onSecondaryContainer),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                notice.trim(),
                                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSecondaryContainer),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            for (var i = 0; i < data.items.length; i++) _buildItemCard(context, data.items[i], i),
          ],
        ),
      ),
    );
  }

  Widget _buildItemCard(BuildContext context, AnswerReviewItem item, int index) {
    final theme = Theme.of(context);
    final hasHtmlAnswer = item.myAnswerHtml.contains('<');
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${index + 1}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(item.typeName, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary)),
              ],
            ),
            const SizedBox(height: 8),
            HtmlContent(item.titleHtml, style: theme.textTheme.bodyLarge?.copyWith(height: 1.5)),
            if (item.optionHtmls.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final opt in item.optionHtmls)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: HtmlContent(opt, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
                ),
            ],
            const SizedBox(height: 10),
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.fact_check_outlined, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Text('我的答案', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
              ],
            ),
            const SizedBox(height: 6),
            if (item.myAnswerHtml.trim().isNotEmpty || item.myAnswerText.trim().isNotEmpty)
              hasHtmlAnswer
                  ? HtmlContent(item.myAnswerHtml, style: theme.textTheme.bodyMedium?.copyWith(height: 1.5))
                  : Text(
                      item.myAnswerText.isNotEmpty ? item.myAnswerText : item.myAnswerHtml,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                    )
            else
              Text('未作答', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            if (item.attachments.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final att in item.attachments) AttachmentTile(attachment: att),
            ],
            if (item.correctAnswerText.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.check_circle_outline, size: 16, color: Colors.green.shade700),
                  const SizedBox(width: 6),
                  Text('正确答案', style: theme.textTheme.labelLarge?.copyWith(color: Colors.green.shade700)),
                ],
              ),
              const SizedBox(height: 4),
              Text(item.correctAnswerText, style: theme.textTheme.bodyMedium?.copyWith(height: 1.5)),
            ],
          ],
        ),
      ),
    );
  }
}
