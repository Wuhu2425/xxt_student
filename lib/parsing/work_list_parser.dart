import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/assignment.dart';
import '../models/course.dart';

/// 解析作业列表 HTML（兼容 web 版 mooc2/work/list 与 mobile 版 work/task-list）。
List<Assignment> parseWorkListHtml(
  String htmlText, {
  required Course course,
  required Uri baseUri,
  DateTime? now,
}) {
  final doc = html_parser.parse(htmlText);
  final items = <Assignment>[];
  final seen = <String>{};

  for (final li in doc.querySelectorAll('li')) {
    final onclick = (li.attributes['onclick'] ?? '');
    if (!onclick.contains('goTask')) continue;

    final dataAttr = (li.attributes['data'] ?? '').trim();
    final data1 = (li.attributes['data1'] ?? '').trim();
    final isUrl = dataAttr.startsWith('http') || dataAttr.startsWith('/');

    String? detailUrl;
    if (isUrl) {
      detailUrl = baseUri.resolve(dataAttr).toString();
    }

    final titleEl = li.querySelector('p.overHidden2.fl') ??
        li.querySelector('p.overHidden2') ??
        li.querySelector('p');
    final statusEl = li.querySelector('p.status.fl') ?? li.querySelector('p.status') ?? li.querySelector('span.status');
    var status = statusEl?.text.trim() ?? '';
    if (status.isEmpty) {
      // mobile 版：第一个不带 class 的 span 是状态
      for (final span in li.querySelectorAll('span')) {
        final cls = (span.attributes['class'] ?? '');
        if (cls.trim().isEmpty) {
          status = span.text.trim();
          break;
        }
      }
    }
    final title = (titleEl?.text.trim() ?? '').isNotEmpty ? titleEl!.text.trim() : '(作业)';

    String? deadlineText;
    final fr = li.querySelector('.fr');
    if (fr != null && fr.text.trim().isNotEmpty) {
      deadlineText = fr.text.trim();
    } else {
      final text = li.text;
      final m = RegExp(r'(剩余[^\s]+|已截止|已过期|\d{4}[-/]\d{1,2}[-/]\d{1,2}\s+\d{1,2}:\d{2}[^\s]*)').firstMatch(text);
      if (m != null) deadlineText = m.group(1)?.trim();
    }

    String? rawId;
    String? workId;
    String? answerId;
    if (data1.isNotEmpty) rawId = data1;
    if (detailUrl != null) {
      final q = Uri.tryParse(detailUrl)?.queryParameters;
      workId = q?['workId'] ?? q?['workid'] ?? q?['taskrefId'];
      answerId = q?['answerId'] ?? q?['workAnswerId'] ?? q?['answerid'];
      rawId ??= workId;
    }
    if (workId == null && rawId != null && RegExp(r'^\d+$').hasMatch(rawId)) workId = rawId;
    if (rawId == null && dataAttr.isNotEmpty && !isUrl) rawId = dataAttr;
    rawId ??= detailUrl ?? '$title@${items.length}';
    final id = '${course.id}-$rawId';

    if (!seen.add(id)) continue;

    items.add(Assignment(
      id: id,
      courseId: course.id,
      courseName: course.name,
      title: title.isEmpty ? '(作业)' : title,
      status: status,
      detailUrl: detailUrl,
      deadlineText: deadlineText,
      dueDate: parseDeadlineText(deadlineText, now: now),
      workId: workId,
      answerId: answerId,
      classId: course.classId,
      cpi: course.cpi,
    ));
  }
  return items;
}

/// 解析「作业中心」stu-work 页面：全账号最近作业（含本学期全部作业）。
List<Assignment> parseStuWorkHtml(
  String htmlText, {
  required Map<String, Course> courseById,
  required Uri baseUri,
  DateTime? now,
}) {
  final doc = html_parser.parse(htmlText);
  final items = <Assignment>[];
  final seen = <String>{};

  for (final li in doc.querySelectorAll('li')) {
    final onclick = li.attributes['onclick'] ?? '';
    if (!onclick.contains('goTask')) continue;
    final dataAttr = (li.attributes['data'] ?? '').trim();
    if (!dataAttr.startsWith('http') && !dataAttr.startsWith('/')) continue;
    final detailUrl = baseUri.resolve(dataAttr).toString();
    final q = Uri.tryParse(detailUrl)?.queryParameters ?? const <String, String>{};
    final courseId = q['courseId'] ?? q['courseid'] ?? '';
    final workId = q['taskrefId'] ?? q['workId'] ?? q['workid'] ?? '';

    final titleEl = li.querySelector('p');
    final title = (titleEl?.text.trim().isNotEmpty ?? false) ? titleEl!.text.trim() : '(作业)';

    var status = '';
    final statusEl = li.querySelector('span.status');
    if (statusEl != null && statusEl.text.trim().isNotEmpty) {
      status = statusEl.text.trim();
    } else {
      for (final span in li.querySelectorAll('span')) {
        final cls = (span.attributes['class'] ?? '').trim();
        if (cls.isNotEmpty) continue;
        final txt = span.text.trim();
        if (txt.isEmpty || txt.startsWith('《')) continue;
        status = txt;
        break;
      }
    }

    final fr = li.querySelector('span.fr');
    final deadlineText = fr?.text.trim();

    final course = courseById[courseId];
    final id = courseId.isNotEmpty
        ? '$courseId-$workId'
        : (detailUrl.isNotEmpty ? detailUrl : '$title@${items.length}');
    if (!seen.add(id)) continue;

    items.add(Assignment(
      id: id,
      courseId: courseId,
      courseName: course?.name ?? '课程',
      title: title.isEmpty ? '(作业)' : title,
      status: status,
      detailUrl: detailUrl,
      deadlineText: (deadlineText != null && deadlineText.isNotEmpty) ? deadlineText : null,
      dueDate: parseDeadlineText(deadlineText, now: now),
      workId: workId.isEmpty ? null : workId,
      classId: q['clazzId'] ?? q['clazzid'] ?? course?.classId ?? '',
      cpi: course?.cpi ?? q['cpi'] ?? '',
    ));
  }
  return items;
}

/// 判断列表页是否为空（无作业/无权限）。
bool isWorkListEmpty(String htmlText) {
  if (htmlText.contains('暂无作业')) return true;
  final doc = html_parser.parse(htmlText);
  for (final li in doc.querySelectorAll('li')) {
    if (li.attributes['onclick']?.contains('goTask') == true) return false;
  }
  return htmlText.contains('class="empty"') || htmlText.contains("class='empty'");
}

/// 从课程中间页提取隐藏域 workEnc / openc / enc。
class CourseMiddleTokens {
  const CourseMiddleTokens({this.workEnc, this.openc, this.enc});
  final String? workEnc;
  final String? openc;
  final String? enc;
}

CourseMiddleTokens parseCourseMiddleHtml(String htmlText) {
  final doc = html_parser.parse(htmlText);
  return CourseMiddleTokens(
    workEnc: _hiddenValue(doc, htmlText, 'workEnc'),
    openc: _hiddenValue(doc, htmlText, 'openc'),
    enc: _hiddenValue(doc, htmlText, 'enc'),
  );
}

String? _hiddenValue(dom.Document doc, String htmlText, String key) {
  for (final input in doc.querySelectorAll('input')) {
    final id = input.attributes['id'];
    final name = input.attributes['name'];
    if (id == key || name == key) {
      final v = input.attributes['value'];
      if (v != null && v.isNotEmpty) return v;
    }
  }
  // 兜底：JS 变量形式 var workEnc = "..."
  final m = RegExp('$key\\s*[:=]\\s*["\']([^"\']+)["\']').firstMatch(htmlText);
  return m?.group(1);
}
