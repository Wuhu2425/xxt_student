import 'assignment.dart';
import 'attachment.dart';

/// 查看回答/查看题目时的一道题。
class AnswerReviewItem {
  const AnswerReviewItem({
    required this.typeName,
    required this.titleHtml,
    required this.titleText,
    this.optionHtmls = const [],
    this.myAnswerHtml = '',
    this.myAnswerText = '',
    this.attachments = const [],
    this.correctAnswerText = '',
  });

  final String typeName;
  final String titleHtml;
  final String titleText;
  final List<String> optionHtmls;
  final String myAnswerHtml;
  final String myAnswerText;
  final List<Attachment> attachments;
  final String correctAnswerText;
}

/// 作业的只读回顾数据。
class AnswerReviewData {
  const AnswerReviewData({
    required this.assignment,
    required this.items,
    this.notice,
  });

  final Assignment assignment;
  final List<AnswerReviewItem> items;
  final String? notice;
}
