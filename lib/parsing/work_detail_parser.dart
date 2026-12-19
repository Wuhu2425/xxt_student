import 'package:html/parser.dart' as html_parser;

import '../models/assignment.dart';
import '../models/assignment_detail.dart';
import '../models/attachment.dart';
import 'attachment_extractor.dart';

/// 解析作业详情页：元数据 + 老师附件 + 页面内嵌的“我的提交”文件线索。
AssignmentDetail parseWorkDetailHtml(
  String htmlText, {
  required Assignment assignment,
  required Uri pageUri,
}) {
  final doc = html_parser.parse(htmlText);
  final flat = (doc.body?.text ?? htmlText).replaceAll(RegExp(r'\s+'), ' ').trim();

  final questionCount = _matchInt(RegExp(r'题量\s*[:：]\s*(\d+)'), flat) ??
      _matchInt(RegExp(r'共\s*(\d+)\s*题'), flat);
  final fullScore = _matchDouble(RegExp(r'满分\s*[:：]\s*(\d+(?:\.\d+)?)'), flat);

  String? startTime;
  String? deadline;
  final timeInfo = parseWorkTimeFromDetailHtml(htmlText);
  startTime = _formatDetailTime(timeInfo.start);
  deadline = _formatDetailTime(timeInfo.end);

  double? score = _matchDouble(RegExp(r'智能分析\s*(\d+(?:\.\d+)?)\s*分'), flat) ??
      _matchDouble(RegExp(r'(?:得分|总评|成绩|批阅)\s*[:：]?\s*(\d+(?:\.\d+)?)\s*分'), flat);

  // 详情页里“我的答案/提交内容”容器（dd.stuAnswerContent / .stuAnswerArea 等）。
  // 注意：不能用过宽的 [id*="submit"] —— 整页答题区是 <form id="submitForm">，
  // 题干附件（h3.mark_name 内的 objectid）也在其中，会被误判成提交文件。
  final submissionsFromPage = <Attachment>[];
  for (final selector in const [
    'dd.stuAnswerContent',
    '.stuAnswerContent',
    '.stuAnswerArea',
    '[class*="myAnswer"]',
    '[class*="mySubmit"]',
  ]) {
    for (final el in doc.querySelectorAll(selector)) {
      final list = extractAttachments(
        el,
        baseUri: pageUri,
        source: AttachmentSource.submission,
      );
      for (final a in list) {
        if (!submissionsFromPage.any((s) => s.url == a.url)) submissionsFromPage.add(a);
      }
    }
  }
  // 待批阅/可重做作业的详情页仍是作答页（dowork）：已提交的答案 HTML 被转义后放在
  // textarea#answerXXX 中（例如简答题的附件 iframe），需要解码后再提取其中的附件。
  for (final textarea in doc.querySelectorAll('textarea')) {
    final id = (textarea.attributes['id'] ?? '');
    final name = (textarea.attributes['name'] ?? '');
    if (!id.startsWith('answer') && !name.startsWith('answer')) continue;
    final content = textarea.text.trim();
    if (content.isEmpty) continue;
    if (!content.contains('objectid') && !content.contains('attach-iframe')) continue;
    try {
      final answerDoc = html_parser.parse(content);
      final list = extractAttachments(
        answerDoc.body ?? answerDoc.documentElement,
        baseUri: pageUri,
        source: AttachmentSource.submission,
      );
      for (final a in list) {
        if (!submissionsFromPage.any((s) => s.url == a.url)) submissionsFromPage.add(a);
      }
    } catch (_) {
      // 答案解析失败不影响其它内容
    }
  }
  final submissionUrls = submissionsFromPage.map((e) => e.url).toSet();

  final teacherAttachments = extractAttachments(
    doc.body ?? doc.documentElement,
    baseUri: pageUri,
    source: AttachmentSource.teacher,
  ).where((a) => !submissionUrls.contains(a.url)).toList();

  return AssignmentDetail(
    assignment: assignment,
    questionCount: questionCount,
    fullScore: fullScore,
    startTime: startTime,
    deadline: deadline,
    deadlineDate: timeInfo.end,
    score: score,
    teacherAttachments: teacherAttachments,
    submissions: submissionsFromPage.isEmpty
        ? const []
        : [SubmissionRecord(times: 1, attachments: submissionsFromPage)],
  );
}

/// 作业详情页的时间信息（作答开始/结束）。
class WorkTimeInfo {
  const WorkTimeInfo({this.start, this.end});

  final DateTime? start;
  final DateTime? end;

  /// 「最近 6 个月」过滤用的时间锚点：优先截止时间，没有截止时间用开始时间。
  DateTime? get anchor => end ?? start;

  bool get isEmpty => start == null && end == null;
}

/// 日期时间 token：可选年份 + 月日 + 时分（支持 - / 年月日）。
const String _dateToken = r'(?:(\d{4})[-/年])?(\d{1,2})[-/月](\d{1,2})日?\s*(\d{1,2}):(\d{2})';

/// 从作业详情页 HTML（web 版或移动版）解析作答开始/截止时间。
///
/// 支持：
/// - web：`作答时间: 10-27 11:33 至 11-30 11:33`、`作答时间: 2025-12-03 15:19 至 2025-12-17 15:19`
/// - 移动：`开始时间：12-13 16:23` + `截止时间：12-16 19:31`（也支持 2026-12-16 / 12月16日 19:31）
WorkTimeInfo parseWorkTimeFromDetailHtml(String htmlText, {DateTime? now}) {
  final base = now ?? DateTime.now();
  final doc = html_parser.parse(htmlText);
  final flat = (doc.body?.text ?? htmlText).replaceAll(RegExp(r'\s+'), ' ');

  // web 详情页：作答时间 start 至 end
  final range = RegExp('作答时间\\s*[:：]\\s*$_dateToken\\s*至\\s*$_dateToken').firstMatch(flat);
  if (range != null) {
    final start = _dateFromMatch(range, 1, ref: base);
    final end = _dateFromMatch(range, 6, ref: start ?? base, minDate: start);
    return WorkTimeInfo(start: start, end: end);
  }

  // 移动详情页：开始时间 / 截止时间（分别出现）
  DateTime? start;
  final startMatch = RegExp('开始时间\\s*[:：]\\s*$_dateToken').firstMatch(flat);
  if (startMatch != null) {
    start = _dateFromMatch(startMatch, 1, ref: base);
  }

  DateTime? end;
  final endMatch = RegExp('(?:截止时间|结束时间)\\s*[:：]\\s*$_dateToken').firstMatch(flat);
  if (endMatch != null) {
    end = _dateFromMatch(endMatch, 1, ref: start ?? base, minDate: start);
  }
  return WorkTimeInfo(start: start, end: end);
}

/// 兼容旧接口：只取截止时间。
DateTime? parseDeadlineFromDetailHtml(String htmlText, {DateTime? now}) =>
    parseWorkTimeFromDetailHtml(htmlText, now: now).end;

DateTime? _dateFromMatch(
  Match m,
  int offset, {
  required DateTime ref,
  DateTime? minDate,
}) {
  final yearStr = m.group(offset);
  final month = int.parse(m.group(offset + 1)!);
  final day = int.parse(m.group(offset + 2)!);
  final hour = int.parse(m.group(offset + 3)!);
  final minute = int.parse(m.group(offset + 4)!);
  if (yearStr != null) {
    return DateTime(int.parse(yearStr), month, day, hour, minute);
  }

  // 详情页对「当前年」的日期省略年份，因此默认取 ref.year。
  var candidate = DateTime(ref.year, month, day, hour, minute);
  if (minDate != null) {
    // 结束时间不能早于开始时间（跨年时顺延一年）
    if (candidate.isBefore(minDate)) {
      candidate = DateTime(ref.year + 1, month, day, hour, minute);
    }
  } else if (candidate.difference(ref).inDays > 180) {
    // 没有年份参照且落在 180 天之后，视为上一年的日期（如 1 月看 12 月的日期）
    candidate = DateTime(ref.year - 1, month, day, hour, minute);
  }
  return candidate;
}

String? _formatDetailTime(DateTime? dt) {
  if (dt == null) return null;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
}

/// 从详情页 URL 提取作业相关参数（workId / workAnswerId / cpi）。
class WorkUrlParams {
  const WorkUrlParams({this.workId, this.workAnswerId, this.cpi, this.courseId, this.classId});
  final String? workId;
  final String? workAnswerId;
  final String? cpi;
  final String? courseId;
  final String? classId;

  factory WorkUrlParams.fromUri(Uri? uri) {
    if (uri == null) return const WorkUrlParams();
    final q = uri.queryParameters;
    return WorkUrlParams(
      workId: q['workId'] ?? q['workid'] ?? q['jobid'],
      workAnswerId: q['workAnswerId'] ?? q['workAnswerid'] ?? q['answerId'],
      cpi: q['cpi'],
      courseId: q['courseId'] ?? q['courseid'],
      classId: q['classId'] ?? q['clazzid'] ?? q['classid'],
    );
  }
}

int? _matchInt(RegExp re, String text) {
  final m = re.firstMatch(text);
  return m == null ? null : int.tryParse(m.group(1)!);
}

double? _matchDouble(RegExp re, String text) {
  final m = re.firstMatch(text);
  return m == null ? null : double.tryParse(m.group(1)!);
}

/// 解析记录列表 HTML：第 N 次 / 得分。
List<SubmissionRecord> parseRecordListHtml(String htmlText) {
  final flat = htmlText.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ');
  final results = <SubmissionRecord>[];
  final seen = <int>{};
  final re = RegExp(r'第\s*(\d+)\s*次');
  for (final m in re.allMatches(flat)) {
    final times = int.tryParse(m.group(1)!);
    if (times == null || !seen.add(times)) continue;
    final after = flat.substring(m.end, (m.end + 120).clamp(0, flat.length));
    final scoreMatch = RegExp(r'([\d.]+)\s*分').firstMatch(after);
    results.add(SubmissionRecord(
      times: times,
      score: scoreMatch == null ? null : double.tryParse(scoreMatch.group(1)!),
    ));
  }
  results.sort((a, b) => b.times.compareTo(a.times));
  return results;
}

/// 解析单次作答记录详情页：得分 + 提交附件。
SubmissionRecord parseRecordDetailHtml(
  String htmlText, {
  required int times,
  required Uri baseUri,
}) {
  final doc = html_parser.parse(htmlText);
  final flat = (doc.body?.text ?? htmlText).replaceAll(RegExp(r'\s+'), ' ').trim();

  double? score = _matchDouble(RegExp(r'本次成绩\s*([\d.]+)\s*分'), flat) ??
      _matchDouble(RegExp(r'(?:得分|成绩)\s*[:：]?\s*([\d.]+)\s*分'), flat);

  final attachments = extractAttachments(
    doc.body ?? doc.documentElement,
    baseUri: baseUri,
    source: AttachmentSource.submission,
  );

  String? summary;
  final myAnswers = RegExp(r'我的答案[:：]?\s*([^。]{0,80})').allMatches(flat).map((m) => m.group(1)?.trim()).whereType<String>().toList();
  if (myAnswers.isNotEmpty) {
    summary = myAnswers.take(3).join('；');
  }

  return SubmissionRecord(times: times, score: score, attachments: attachments, summary: summary);
}
