import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/answer_review.dart';
import '../models/assignment.dart';
import '../models/attachment.dart';
import 'attachment_extractor.dart';

/// 解析已批阅作业的查看页（mooc2/work/view）为只读回顾数据。
AnswerReviewData parseAnswerReviewHtml(
  String htmlText, {
  required Assignment assignment,
  required Uri pageUri,
  String? notice,
}) {
  final doc = html_parser.parse(htmlText);
  final blocks = doc.querySelectorAll('div.questionLi');
  final items = <AnswerReviewItem>[];

  for (final block in blocks) {
    final h3 = block.querySelector('h3.mark_name') ?? block.querySelector('h3');
    if (h3 == null) continue;

    var typeName = '';
    final shallow = h3.querySelector('span.colorShallow');
    if (shallow != null) {
      typeName = shallow.text.replaceAll(RegExp(r'[()（）]'), '').trim();
    }
    if (typeName.isEmpty) {
      typeName = (block.attributes['typeName'] ?? '').trim();
    }
    if (typeName.isEmpty) typeName = '题目';

    var titleHtml = '';
    final qt = h3.querySelector('span.qtContent');
    if (qt != null) {
      titleHtml = qt.innerHtml.trim();
    } else {
      for (final s in h3.querySelectorAll('span.colorShallow')) {
        s.remove();
      }
      for (final node in List<dom.Node>.from(h3.nodes)) {
        if (node is dom.Text) {
          final cleaned = node.text.replaceFirst(RegExp(r'^\s*\d+\s*[.．、]\s*'), '');
          if (cleaned.trim().isEmpty) {
            node.remove();
          } else {
            node.text = cleaned;
            break;
          }
        } else {
          break;
        }
      }
      titleHtml = h3.innerHtml.trim();
    }
    final titleText = _htmlToPlain(titleHtml);

    final optionHtmls = <String>[];
    for (final li in block.querySelectorAll('ul.mark_letter li')) {
      final html = li.innerHtml.trim();
      if (html.isNotEmpty) optionHtmls.add(html);
    }

    var myAnswerHtml = '';
    var myAnswerText = '';
    var attachments = const <Attachment>[];
    final answerEl = block.querySelector('.stuAnswerContent');
    if (answerEl != null) {
      myAnswerHtml = answerEl.innerHtml.trim();
      myAnswerText = _htmlToPlain(myAnswerHtml);
      attachments = extractAttachments(
        answerEl,
        baseUri: pageUri,
        source: AttachmentSource.submission,
      );
    }

    var correctText = '';
    final correctEl = block.querySelector('.rightAnswerContent');
    if (correctEl != null) {
      correctText = _htmlToPlain(correctEl.innerHtml.trim());
    }

    items.add(AnswerReviewItem(
      typeName: typeName,
      titleHtml: titleHtml.isEmpty ? titleText : titleHtml,
      titleText: titleText.isEmpty ? '(题目)' : titleText,
      optionHtmls: optionHtmls,
      myAnswerHtml: myAnswerHtml,
      myAnswerText: myAnswerText,
      attachments: attachments,
      correctAnswerText: correctText,
    ));
  }

  if (items.isEmpty) {
    throw const FormatException('未找到题目内容');
  }
  return AnswerReviewData(assignment: assignment, items: items, notice: notice);
}

String _htmlToPlain(String html) {
  if (html.isEmpty) return '';
  if (!html.contains('<') && !html.contains('&')) return html.trim();
  final prepared = html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</div\s*>', caseSensitive: false), '\n');
  final fragment = html_parser.parseFragment(prepared);
  final text = fragment.text ?? '';
  return text
      .replaceAll('\u00a0', ' ')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}
