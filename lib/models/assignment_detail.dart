import 'assignment.dart';
import 'attachment.dart';

/// 作业详情页解析结果。
class AssignmentDetail {
  const AssignmentDetail({
    required this.assignment,
    this.questionCount,
    this.fullScore,
    this.startTime,
    this.deadline,
    this.deadlineDate,
    this.score,
    this.teacherAttachments = const [],
    this.submissions = const [],
    this.note,
  });

  final Assignment assignment;
  final int? questionCount;
  final double? fullScore;
  final String? startTime;
  final String? deadline;

  /// 解析出的截止时间（用于判断已提交作业是否还能修改）。
  final DateTime? deadlineDate;
  final double? score;
  final List<Attachment> teacherAttachments;
  final List<SubmissionRecord> submissions;

  /// 解析或请求过程中的提示信息（非致命）。
  final String? note;
}

/// 一次作业提交记录。
class SubmissionRecord {
  const SubmissionRecord({
    required this.times,
    this.score,
    this.attachments = const [],
    this.summary,
  });

  /// 第几次提交。
  final int times;
  final double? score;
  final List<Attachment> attachments;

  /// 简单摘要（如批阅状态/作答文本片段）。
  final String? summary;
}
