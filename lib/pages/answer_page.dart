import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/work_service.dart';
import '../models/answer_form.dart';
import '../models/assignment.dart';
import '../state/session_controller.dart';
import '../widgets/html_content.dart';
import 'answer_review_page.dart';

/// 作业作答页：加载作答表单、填写答案并提交。
class AnswerPage extends StatefulWidget {
  const AnswerPage({super.key, required this.assignment});
  final Assignment assignment;

  @override
  State<AnswerPage> createState() => _AnswerPageState();
}

class _AnswerPageState extends State<AnswerPage> {
  AnswerForm? _form;
  bool _loading = true;
  String? _error;
  bool _submitting = false;
  bool _savingDraft = false;
  bool _draftApplied = false;

  final Map<String, String> _singleChoice = {};
  final Map<String, Set<String>> _multiChoice = {};
  final Map<String, TextEditingController> _essayControllers = {};
  final Map<String, List<TextEditingController>> _blankControllers = {};
  final Map<String, List<AnswerAttachment>> _attachments = {};
  final Map<String, bool> _uploading = {};
  final Map<String, double> _uploadProgress = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final c in _essayControllers.values) {
      c.dispose();
    }
    for (final list in _blankControllers.values) {
      for (final c in list) {
        c.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final form = await context.read<SessionController>().workService.fetchAnswerForm(widget.assignment);
      if (!mounted) return;
      _initControllers(form);
      _applyInitialDraft(form);
      setState(() {
        _form = form;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (e is WorkException && e.code == 'NOT_EDITABLE') {
        // 已批改/不可修改：自动切换为只读查看回答
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => AnswerReviewPage(
              assignment: widget.assignment,
              notice: '该作业已批改或不可修改，当前仅可查看题目与上次作答内容',
            ),
          ),
        );
        return;
      }
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _initControllers(AnswerForm form) {
    for (final q in form.questions) {
      if (q.isEssay) {
        _essayControllers.putIfAbsent(q.id, () => TextEditingController());
      } else if (q.isCompletion) {
        _blankControllers.putIfAbsent(
          q.id,
          () => List.generate(q.blankCount, (_) => TextEditingController()),
        );
      }
    }
  }

  /// 把页面中已暂存/已保存的作答回填到编辑状态（仅首次加载时执行）。
  void _applyInitialDraft(AnswerForm form) {
    if (_draftApplied) return;
    _draftApplied = true;
    final draft = form.initialDraft;
    if (draft == null) return;
    for (final q in form.questions) {
      if (q.isSingle || q.isJudgement) {
        final v = draft.choices[q.id];
        if (v != null && v.isNotEmpty) _singleChoice[q.id] = v;
      } else if (q.isMultiple) {
        final v = draft.choices[q.id];
        if (v != null && v.isNotEmpty) {
          _multiChoice[q.id] = v.split('').where((e) => e.trim().isNotEmpty).toSet();
        }
      } else if (q.isCompletion) {
        final vals = draft.blanks[q.id];
        if (vals != null) {
          final ctrls = _blankControllers[q.id] ?? const <TextEditingController>[];
          for (var i = 0; i < ctrls.length && i < vals.length; i++) {
            if (ctrls[i].text.isEmpty) ctrls[i].text = vals[i];
          }
        }
      } else if (q.isEssay) {
        final text = draft.essays[q.id];
        final c = _essayControllers[q.id];
        if (text != null && text.isNotEmpty && c != null && c.text.isEmpty) {
          c.text = text;
        }
        final atts = draft.attachments[q.id];
        if (atts != null && atts.isNotEmpty) {
          _attachments[q.id] = List<AnswerAttachment>.of(atts);
        }
      }
    }
  }

  /// 暂存草稿（pyFlag=1，不提交，下次打开作答页会回填）。
  Future<void> _onSaveDraft() async {
    final form = _form;
    if (form == null || _submitting || _savingDraft) return;
    if (form.unsupportedQuestions.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('该作业包含暂不支持的题型，无法暂存')),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _savingDraft = true);
    try {
      final msg = await context
          .read<SessionController>()
          .workService
          .submitAnswers(form, _buildDraft(form), saveOnly: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg.isNotEmpty ? '已暂存：$msg' : '已暂存，下次打开可继续作答')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('暂存失败：$e')));
    } finally {
      if (mounted) setState(() => _savingDraft = false);
    }
  }

  int _unansweredCount(AnswerForm form) {
    var n = 0;
    for (final q in form.questions) {
      if (!q.isSupported) {
        n++;
        continue;
      }
      if (q.isSingle || q.isJudgement) {
        if ((_singleChoice[q.id] ?? '').isEmpty) n++;
      } else if (q.isMultiple) {
        if ((_multiChoice[q.id] ?? const <String>{}).isEmpty) n++;
      } else if (q.isCompletion) {
        final ctrls = _blankControllers[q.id] ?? const <TextEditingController>[];
        if (ctrls.isEmpty || ctrls.any((c) => c.text.trim().isEmpty)) n++;
      } else if (q.isEssay) {
        final c = _essayControllers[q.id];
        final hasText = c != null && c.text.trim().isNotEmpty;
        final hasAtts = (_attachments[q.id] ?? const <AnswerAttachment>[]).isNotEmpty;
        if (!hasText && !hasAtts) n++;
      }
    }
    return n;
  }

  AnswerDraft _buildDraft(AnswerForm form) {
    final draft = AnswerDraft();
    for (final q in form.questions) {
      if (q.isSingle || q.isJudgement) {
        draft.choices[q.id] = _singleChoice[q.id] ?? '';
      } else if (q.isMultiple) {
        final keys = (_multiChoice[q.id] ?? const <String>{}).toList()..sort();
        draft.choices[q.id] = keys.join();
      } else if (q.isCompletion) {
        final ctrls = _blankControllers[q.id] ?? const <TextEditingController>[];
        draft.blanks[q.id] = ctrls.map((c) => c.text.trim()).toList();
      } else if (q.isEssay) {
        draft.essays[q.id] = _essayControllers[q.id]?.text.trim() ?? '';
        final atts = _attachments[q.id];
        if (atts != null && atts.isNotEmpty) {
          draft.attachments[q.id] = List<AnswerAttachment>.of(atts);
        }
      }
    }
    return draft;
  }

  Future<void> _pickAttachments(AnswerQuestion q) async {
    final form = _form;
    if (form == null || _uploading[q.id] == true || _submitting) return;
    List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('选择文件失败：$e')));
      }
      return;
    }
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _uploading[q.id] = true;
      _uploadProgress[q.id] = 0;
    });
    final service = context.read<SessionController>().workService;
    try {
      for (final f in picked) {
        final path = f.path;
        if (path == null) continue;
        try {
          final att = await service.uploadAnswerAttachment(
            form,
            path,
            fileName: f.name,
            onProgress: (sent, total) {
              if (!mounted || total <= 0) return;
              setState(() => _uploadProgress[q.id] = sent / total);
            },
          );
          if (!mounted) return;
          setState(() {
            _attachments.putIfAbsent(q.id, () => <AnswerAttachment>[]).add(att);
            _uploadProgress[q.id] = 0;
          });
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('${f.name} 上传失败：$e')),
            );
          }
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _uploading.remove(q.id);
          _uploadProgress.remove(q.id);
        });
      }
    }
  }

  Future<void> _onSubmit() async {
    final form = _form;
    if (form == null || _submitting) return;
    if (form.unsupportedQuestions.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('该作业包含暂不支持的题型，无法在本客户端提交')),
      );
      return;
    }

    final unanswered = _unansweredCount(form);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认提交'),
        content: Text(
          unanswered > 0 ? '还有 $unanswered 题未作答，确认仍然提交吗？' : '确认提交作业吗？提交后可能无法修改。',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(unanswered > 0 ? '仍然提交' : '提交'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      final msg = await context
          .read<SessionController>()
          .workService
          .submitAnswers(form, _buildDraft(form));
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('提交成功'),
          content: Text(msg),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('好的')),
          ],
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('提交失败'),
          content: Text('$e'),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final form = _form;
    final canSubmit = form != null && form.unsupportedQuestions.isEmpty && !_loading && _error == null;
    return Scaffold(
      appBar: AppBar(title: const Text('作答')),
      body: _buildBody(context),
      bottomNavigationBar: canSubmit
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: (_submitting || _savingDraft) ? null : _onSaveDraft,
                      icon: _savingDraft
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined),
                      label: Text(_savingDraft ? '暂存中…' : '暂存'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _submitting ? null : _onSubmit,
                        icon: _submitting
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.send_outlined),
                        label: Text(_submitting ? '正在提交…' : '提交作业'),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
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
            Text('正在加载作答页…'),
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
    final form = _form!;
    final theme = Theme.of(context);
    final objective = form.questions
        .where((q) => q.isSingle || q.isMultiple || q.isJudgement || q.isCompletion)
        .length;
    final subjective = form.questions.length - objective;

    return SelectionArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.assignment.title,
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.assignment.courseName,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '共 ${form.questions.length} 题 · 客观题 $objective 题 · 主观题 $subjective 题',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          if (form.unsupportedQuestions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded, color: theme.colorScheme.onErrorContainer),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '该作业包含暂不支持的题型（'
                        '${form.unsupportedQuestions.map((q) => q.typeName).toSet().join('、')}），'
                        '请前往学习通 App 完成作答。',
                        style: TextStyle(color: theme.colorScheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 4),
          for (var i = 0; i < form.questions.length; i++) _buildQuestionCard(context, form.questions[i], i),
          ],
        ),
      ),
    );
  }

  Widget _buildQuestionCard(BuildContext context, AnswerQuestion q, int index) {
    final theme = Theme.of(context);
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
                Text(q.typeName, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary)),
              ],
            ),
            const SizedBox(height: 8),
            if (q.titleHtml.isNotEmpty)
              HtmlContent(q.titleHtml, style: theme.textTheme.bodyLarge?.copyWith(height: 1.5))
            else
              Text(q.title, style: theme.textTheme.bodyLarge?.copyWith(height: 1.5)),
            const SizedBox(height: 8),
            if (q.isSingle || q.isJudgement) ..._choiceOptions(context, q, multi: false),
            if (q.isMultiple) ..._choiceOptions(context, q, multi: true),
            if (q.isCompletion) ..._completionFields(context, q),
            if (q.isEssay) _essayInputBox(context, q),
            if (!q.isSupported)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '暂不支持在客户端作答该题型（${q.typeName}）',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _choiceOptions(BuildContext context, AnswerQuestion q, {required bool multi}) {
    final theme = Theme.of(context);
    final selected = _singleChoice[q.id] ?? '';
    final selectedMulti = _multiChoice[q.id] ?? <String>{};
    return q.options.map((opt) {
      final isSelected = multi ? selectedMulti.contains(opt.key) : selected == opt.key;
      final label = q.isJudgement ? opt.label : '${opt.key}. ${opt.label}';
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: _submitting
            ? null
            : () {
                setState(() {
                  if (multi) {
                    final set = _multiChoice.putIfAbsent(q.id, () => <String>{});
                    if (!set.add(opt.key)) set.remove(opt.key);
                  } else {
                    _singleChoice[q.id] = opt.key;
                  }
                });
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                multi
                    ? (isSelected ? Icons.check_box : Icons.check_box_outline_blank)
                    : (isSelected ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                size: 22,
                color: isSelected ? theme.colorScheme.primary : theme.colorScheme.outline,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: opt.labelHtml.isNotEmpty
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!q.isJudgement)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: Text('${opt.key}.', style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
                              ),
                            Expanded(
                              child: HtmlContent(
                                opt.labelHtml,
                                style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                              ),
                            ),
                          ],
                        )
                      : Text(label, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
                ),
              ),
            ],
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _completionFields(BuildContext context, AnswerQuestion q) {
    final ctrls = _blankControllers.putIfAbsent(
      q.id,
      () => List.generate(q.blankCount, (_) => TextEditingController()),
    );
    return [
      for (var i = 0; i < q.blankCount; i++)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            controller: ctrls[i],
            enabled: !_submitting,
            decoration: InputDecoration(
              labelText: '第 ${i + 1} 空',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
    ];
  }

  Widget _essayInputBox(BuildContext context, AnswerQuestion q) {
    final theme = Theme.of(context);
    final ctrl = _essayControllers.putIfAbsent(q.id, () => TextEditingController());
    final list = _attachments[q.id] ?? const <AnswerAttachment>[];
    final uploading = _uploading[q.id] == true;
    final progress = _uploadProgress[q.id];
    final canUpload = _form?.uploadParamsValid == true;
    final imageAtts = list.where((a) => a.isImage).toList();
    final fileAtts = list.where((a) => !a.isImage).toList();

    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: ctrl,
            enabled: !_submitting,
            maxLines: 6,
            minLines: 3,
            decoration: const InputDecoration(
              hintText: '请输入你的答案',
              border: InputBorder.none,
              isDense: true,
            ),
          ),
          if (list.isNotEmpty) ...[
            Divider(height: 14, color: theme.colorScheme.outlineVariant),
            if (imageAtts.isNotEmpty)
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final att in imageAtts) _attachmentImagePreview(context, q, att),
                ],
              ),
            if (fileAtts.isNotEmpty)
              Column(
                children: [
                  for (final att in fileAtts) _attachmentFileTile(theme, q, att),
                ],
              ),
            const SizedBox(height: 4),
          ],
          Row(
            children: [
              TextButton.icon(
                onPressed: (_submitting || uploading || !canUpload) ? null : () => _pickAttachments(q),
                icon: uploading
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          value: (progress != null && progress > 0 && progress < 1) ? progress : null,
                        ),
                      )
                    : const Icon(Icons.attach_file, size: 18),
                label: Text(uploading ? '上传中…' : '添加附件'),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  canUpload ? '支持图片/文档等（单个≤500MB）' : '当前页面不支持上传附件',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _attachmentImagePreview(BuildContext context, AnswerQuestion q, AnswerAttachment att) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: () => showImagePreviewDialog(context, att.previewUrl),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: ChaoxingImage(
              url: att.previewUrl,
              width: 96,
              height: 72,
              fit: BoxFit.cover,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ),
        Positioned(
          top: -8,
          right: -8,
          child: Material(
            color: Colors.black54,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _submitting
                  ? null
                  : () {
                      setState(() {
                        _attachments[q.id]?.removeWhere((e) => e.objectId == att.objectId);
                      });
                    },
              child: const Padding(
                padding: EdgeInsets.all(3),
                child: Icon(Icons.close, size: 14, color: Colors.white),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _attachmentFileTile(ThemeData theme, AnswerQuestion q, AnswerAttachment att) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(8, 4, 2, 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Icon(Icons.insert_drive_file_outlined, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              att.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            att.sizeText,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          IconButton(
            tooltip: '移除附件',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 16),
            onPressed: _submitting
                ? null
                : () {
                    setState(() {
                      _attachments[q.id]?.removeWhere((e) => e.objectId == att.objectId);
                    });
                  },
          ),
        ],
      ),
    );
  }
}
