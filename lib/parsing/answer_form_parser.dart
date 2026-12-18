import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/answer_form.dart';

/// 解析学习通作答页 HTML（mooc2/work/dowork）里的 `#submitForm`。
///
/// 页面不存在表单（已提交/已截止/只读预览）时抛出 [FormatException]。
AnswerForm parseAnswerFormHtml(String htmlText, {required Uri pageUri}) {
  final doc = html_parser.parse(htmlText);
  dom.Element? form = doc.getElementById('submitForm');
  form ??= _findSubmitForm(doc);
  if (form == null) {
    throw const FormatException('未找到作答表单');
  }

  final actionAttr = (form.attributes['action'] ?? '').trim();
  final actionUrl = actionAttr.isNotEmpty ? pageUri.resolve(actionAttr).toString() : '';

  final baseFields = <String, String>{};
  for (final input in form.querySelectorAll('input')) {
    final name = (input.attributes['name'] ?? '').trim();
    if (name.isEmpty) continue;
    if (name.startsWith('answer') || name.startsWith('answertype')) continue;
    baseFields[name] = input.attributes['value'] ?? '';
  }

  final questions = <AnswerQuestion>[];
  for (final el in form.querySelectorAll('div.singleQuesId')) {
    final id = (el.attributes['data'] ?? '').trim();
    if (id.isEmpty) continue;

    final typeInput = el.querySelector('input[name="answertype$id"]');
    final typeCode = (typeInput?.attributes['value'] ?? '').trim();
    final typeName = ((el.attributes['typeName'] ?? '').trim().isNotEmpty)
        ? el.attributes['typeName']!.trim()
        : _typeNameFor(typeCode);

    var title = '';
    var titleHtml = '';
    final h3 = el.querySelector('h3.mark_name') ?? el.querySelector('h3');
    if (h3 != null) {
      title = _cleanTitle(h3.text);
      titleHtml = _extractTitleHtml(h3);
    }

    final options = <AnswerOption>[];
    if (typeCode == '0' || typeCode == '1' || typeCode == '3') {
      for (final opt in el.querySelectorAll('div.answerBg')) {
        final keySpan = opt.querySelector('span.num_option');
        final key = (keySpan?.attributes['data'] ?? keySpan?.text ?? '').trim();
        final labelEl = opt.querySelector('div.answer_p');
        final label = _squash((labelEl?.text ?? opt.text)).trim();
        final labelHtml = (labelEl?.innerHtml ?? '').trim();
        if (key.isNotEmpty) {
          options.add(AnswerOption(key: key, label: label, labelHtml: labelHtml));
        }
      }
    }

    var blankCount = 1;
    if (typeCode == '2') {
      final sizeInput = el.querySelector('input[name="tiankongsize$id"]');
      final parsed = int.tryParse((sizeInput?.attributes['value'] ?? '').trim());
      if (parsed != null && parsed > 0) blankCount = parsed;
    }

    questions.add(AnswerQuestion(
      id: id,
      typeCode: typeCode,
      typeName: typeName,
      title: title.isEmpty ? '(题目)' : title,
      titleHtml: titleHtml,
      options: options,
      blankCount: blankCount,
    ));
  }

  if (questions.isEmpty) {
    throw const FormatException('作答页没有可作答的题目');
  }

  return AnswerForm(
    actionUrl: actionUrl,
    baseFields: baseFields,
    questions: questions,
    uploadEnc: _uploadValue(doc, htmlText, 'uploadEnc', 'uploadEnc'),
    uploadTimeStamp: _uploadValue(doc, htmlText, 'uploadTimeStamp', 'currentTime'),
    uploadUid: _uploadValue(doc, htmlText, 'userId', 'uid'),
    uploadType: _uploadValue(doc, htmlText, 'uploadtype', 'uploadType'),
  );
}

/// 读取附件上传所需参数：优先隐藏 input#id 的 value，其次页面 JS 变量 window["key"]。
String _uploadValue(dom.Document doc, String htmlText, String inputId, String jsKey) {
  final v = doc.getElementById(inputId)?.attributes['value']?.trim();
  if (v != null && v.isNotEmpty) return v;
  final m = RegExp('window\\["$jsKey"\\]\\s*=\\s*[\'"]([^\'"]*)[\'"]').firstMatch(htmlText);
  return m?.group(1)?.trim() ?? '';
}

dom.Element? _findSubmitForm(dom.Document doc) {
  for (final f in doc.querySelectorAll('form')) {
    if ((f.attributes['id'] ?? '') == 'submitForm') return f;
    if ((f.attributes['name'] ?? '') == 'submitForm') return f;
  }
  return null;
}

String _squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ');

/// 提取题干 HTML：去掉题型标签 span.colorShallow 与开头题号，保留图片/段落等内容。
String _extractTitleHtml(dom.Element h3) {
  for (final span in h3.querySelectorAll('span.colorShallow')) {
    span.remove();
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
  return h3.innerHtml.trim();
}

/// 去掉题号（1. / 1、）与紧随其后的题型标签（(单选题)）。
String _cleanTitle(String raw) {
  var s = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  s = s.replaceFirst(RegExp(r'^\d+\s*[.．、]\s*'), '');
  s = s.replaceFirst(RegExp(r'^[（(][^）)]{1,10}[）)]\s*'), '');
  return s.trim();
}

String _typeNameFor(String code) {
  switch (code) {
    case '0':
      return '单选题';
    case '1':
      return '多选题';
    case '2':
      return '填空题';
    case '3':
      return '判断题';
    case '4':
      return '简答题';
    case '5':
      return '名词解释';
    case '6':
      return '论述题';
    case '7':
      return '计算题';
    case '8':
      return '其他';
    case '18':
      return '其他';
    default:
      return '题型$code';
  }
}
