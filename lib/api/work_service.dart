import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/chaoxing_http.dart';
import '../models/answer_form.dart';
import '../models/answer_review.dart';
import '../models/assignment.dart';
import '../models/assignment_detail.dart';
import '../models/attachment.dart';
import '../models/course.dart';
import '../parsing/answer_form_parser.dart';
import '../parsing/answer_review_parser.dart';
import '../parsing/attachment_extractor.dart';
import '../parsing/work_detail_parser.dart';
import '../parsing/work_list_parser.dart';

class AssignmentLoadResult {
  const AssignmentLoadResult({required this.assignments, this.courseErrors = const {}});
  final List<Assignment> assignments;
  final Map<String, String> courseErrors;
}

class _DetailIndex {
  _DetailIndex(this.at, this.byWorkId);
  final DateTime at;
  final Map<String, String> byWorkId;

  bool get fresh => DateTime.now().difference(at) < const Duration(minutes: 2);
}

/// 作业服务：列表、详情、提交记录。
class WorkService {
  WorkService(this.http, {this.timeCacheFile});

  final ChaoxingHttp http;

  /// 作业时间缓存文件（可选）：避免每次启动都重新抓详情页。
  final File? timeCacheFile;

  static const String _middleUrl = 'https://mooc1.chaoxing.com/visit/stucoursemiddle';
  static const String _workListUrl = 'https://mooc1.chaoxing.com/mooc2/work/list';
  static const String _mobileTaskListUrl = 'https://mooc1-api.chaoxing.com/work/task-list';
  static const String _stuWorkUrl = 'https://mooc1-api.chaoxing.com/work/stu-work';
  static const String _recordListUrl = 'https://mooc1.chaoxing.com/mooc-ans/work/record-list';
  static const String _recordDetailUrl = 'https://mooc1.chaoxing.com/mooc-ans/work/record-detail';

  final Map<String, _DetailIndex> _detailIndexCache = {};
  final Map<String, Future<Map<String, String>>> _detailIndexInflight = {};
  final Map<String, WorkTimeInfo?> _timeCache = {};
  bool _timeCacheLoaded = false;
  DateTime _lastWebCall = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _ensureTimeCacheLoaded() async {
    if (_timeCacheLoaded) return;
    _timeCacheLoaded = true;
    final file = timeCacheFile;
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString());
      if (data is Map) {
        data.forEach((key, value) {
          if (value is Map) {
            final s = DateTime.tryParse(value['start']?.toString() ?? '');
            final e = DateTime.tryParse(value['end']?.toString() ?? '');
            _timeCache[key.toString()] = WorkTimeInfo(start: s, end: e);
          } else {
            _timeCache[key.toString()] = null;
          }
        });
      }
    } catch (_) {
      // 缓存文件损坏时忽略
    }
  }

  /// 把已抓取的时间写入本地缓存文件。
  Future<void> saveTimeCache() async {
    final file = timeCacheFile;
    if (file == null || !_timeCacheLoaded) return;
    try {
      await file.parent.create(recursive: true);
      final data = <String, dynamic>{};
      _timeCache.forEach((key, value) {
        data[key] = value == null || value.isEmpty
            ? null
            : {
                if (value.start != null) 'start': value.start!.toIso8601String(),
                if (value.end != null) 'end': value.end!.toIso8601String(),
              };
      });
      await file.writeAsString(jsonEncode(data));
    } catch (_) {}
  }

  /// 获取未完成作业的作答时间（开始/截止）：抓移动端详情页（带 开始时间/截止时间）。
  /// 只对未完成作业调用，避免批量抓 web 详情页触发风控。
  Future<WorkTimeInfo> fetchWorkTimeFor(Assignment assignment) async {
    await _ensureTimeCacheLoaded();
    if (assignment.dueDate != null || assignment.startDate != null) {
      return WorkTimeInfo(start: assignment.startDate, end: assignment.dueDate);
    }
    if (_timeCache.containsKey(assignment.id)) {
      return _timeCache[assignment.id] ?? const WorkTimeInfo();
    }

    WorkTimeInfo info = const WorkTimeInfo();
    final url = assignment.detailUrl;
    if (!assignment.isCompleted && url != null && url.isNotEmpty) {
      final mobile = url.contains('mooc1-api.chaoxing.com') ||
          url.contains('/android/') ||
          url.contains('/work/phone/');
      try {
        final resp = await http.request(url, referer: 'https://mooc1.chaoxing.com', mobile: mobile);
        if (resp.isSuccess && !isAntispiderHtml(resp.text)) {
          info = parseWorkTimeFromDetailHtml(resp.text);
        }
      } catch (e) {
        debugPrint('[XXT] time fetch failed for "${assignment.title}": $e');
      }
    }

    _timeCache[assignment.id] = info.isEmpty ? null : info;
    return info;
  }

  /// 获取「本学期」作业：以作业中心 `stu-work` 为主列表（包含本学期全部作业，
  /// 不受课程作业列表 20 条/页分页限制），并剔除旧学期课程遗留的个位数条目。
  Future<AssignmentLoadResult> fetchCurrentSemesterAssignments(List<Course> courses) async {
    final courseById = {for (final c in courses) c.id: c};
    final resp = await http.request(
      _stuWorkUrl,
      mobile: true,
      referer: 'https://mooc1.chaoxing.com',
    );
    if (isAntispiderHtml(resp.text)) {
      throw WorkException('触发人机验证，请稍后重试');
    }
    if (!resp.isSuccess) {
      throw WorkException('获取作业中心失败（HTTP ${resp.statusCode}）');
    }

    var items = parseStuWorkHtml(
      resp.text,
      courseById: courseById,
      baseUri: Uri.parse('https://mooc1.chaoxing.com'),
    );
    if (items.isEmpty) {
      return const AssignmentLoadResult(assignments: []);
    }

    // 按课程验证：旧学期课程在 stu-work 中只有个别遗留作业（如待批阅/已完成），
    // 其占该课程全部作业比例很低；本学期课程则全部出现在 stu-work 中。
    final byCourse = <String, List<Assignment>>{};
    for (final a in items) {
      byCourse.putIfAbsent(a.courseId, () => []).add(a);
    }
    final keepCourseIds = <String>{};
    for (final entry in byCourse.entries) {
      final courseId = entry.key;
      final course = courseById[courseId];
      if (course == null) {
        keepCourseIds.add(courseId);
        continue;
      }
      try {
        final fullItems = await _fetchViaMobile(course);
        final fullTasks = fullItems.map((e) => e.workId).whereType<String>().toSet();
        if (fullTasks.isEmpty) {
          keepCourseIds.add(courseId);
          continue;
        }
        final swTasks = entry.value.map((e) => e.workId).whereType<String>().toSet();
        final ratio = fullTasks.where(swTasks.contains).length / fullTasks.length;
        if (ratio >= 0.5) {
          keepCourseIds.add(courseId);
        } else {
          debugPrint('[XXT] drop old-semester course "${course.name}" '
              '(in stu-work ${swTasks.intersection(fullTasks).length}/${fullTasks.length})');
        }
      } catch (e) {
        // 课程作业列表接口不可用（如 404）：保留 stu-work 中已有的条目
        debugPrint('[XXT] course check failed for "${course.name}": $e; keep stu-work items');
        keepCourseIds.add(courseId);
      }
    }
    items = items.where((a) => keepCourseIds.contains(a.courseId)).toList();
    items.sort((a, b) {
      final da = a.dueDate ?? DateTime(9999);
      final db = b.dueDate ?? DateTime(9999);
      return da.compareTo(db);
    });
    return AssignmentLoadResult(assignments: items);
  }

  /// 拉取单门课程的作业列表：优先移动端接口（快且不易触发风控），失败降级 web 接口。
  Future<List<Assignment>> fetchAssignmentsForCourse(Course course) async {
    try {
      return await _fetchViaMobile(course);
    } catch (mobileError) {
      debugPrint('[XXT] mobile list failed for ${course.name}: $mobileError; trying web');
      return _fetchViaWeb(course);
    }
  }

  Future<List<Assignment>> _fetchViaWeb(Course course) async {
    await _throttleWeb();
    final middleUri = Uri.parse(_middleUrl).replace(queryParameters: {
      'courseid': course.id,
      'clazzid': course.classId,
      'cpi': course.cpi,
      'ismooc2': '1',
      'v': '2',
    });
    final middle = await http.request(middleUri.toString(), referer: 'https://mooc1.chaoxing.com');
    if (isAntispiderHtml(middle.text)) {
      throw WorkException('触发人机验证，请稍后重试');
    }
    final tokens = parseCourseMiddleHtml(middle.text);
    if (tokens.workEnc == null || tokens.workEnc!.isEmpty) {
      throw WorkException('课程页未生成作业签名（workEnc），该课程可能未开放作业');
    }

    final listUri = Uri.parse(_workListUrl).replace(queryParameters: {
      'courseId': course.id,
      'classId': course.classId,
      'cpi': course.cpi,
      'ut': 's',
      'openc': tokens.openc ?? '',
      'enc': tokens.workEnc!,
      't': DateTime.now().millisecondsSinceEpoch.toString(),
      'stuenc': tokens.enc ?? '',
      'isdisplaytable': '2',
    });
    final list = await http.request(listUri.toString(), referer: 'https://mooc1.chaoxing.com');
    if (isAntispiderHtml(list.text)) {
      throw WorkException('触发人机验证，请稍后重试');
    }
    if (list.text.contains('没有此页面访问权限')) {
      throw WorkException('作业页签名校验失败，请稍后重试');
    }
    if (isWorkListEmpty(list.text)) return const [];
    return parseWorkListHtml(
      list.text,
      course: course,
      baseUri: Uri.parse('https://mooc1.chaoxing.com'),
    );
  }

  Future<void> _throttleWeb() async {
    final now = DateTime.now();
    final elapsed = now.difference(_lastWebCall).inMilliseconds;
    if (elapsed < 900) {
      await Future<void>.delayed(Duration(milliseconds: 900 - elapsed));
    }
    _lastWebCall = DateTime.now();
  }

  Future<List<Assignment>> _fetchViaMobile(Course course) async {
    final results = <Assignment>[];
    var page = 1;
    var totalPages = 1;
    do {
      final uri = Uri.parse(_mobileTaskListUrl).replace(queryParameters: {
        'courseId': course.id,
        'classId': course.classId,
        'cpi': course.cpi,
        if (page > 1) 'pageNum': page.toString(),
      });
      final resp = await http.request(
        uri.toString(),
        mobile: true,
        referer: 'https://mooc1.chaoxing.com',
      );
      if (isAntispiderHtml(resp.text)) {
        throw WorkException('触发人机验证，请稍后重试');
      }
      if (isWorkListEmpty(resp.text)) break;
      results.addAll(parseWorkListHtml(
        resp.text,
        course: course,
        baseUri: Uri.parse('https://mooc1.chaoxing.com'),
      ));
      final tp = RegExp(r'id="totalPage"\s+value="(\d+)"').firstMatch(resp.text);
      totalPages = int.tryParse(tp?.group(1) ?? '') ?? 1;
      page++;
    } while (page <= totalPages && page <= 10);
    return results;
  }

  /// 并发拉取所有课程作业（单课程失败不阻塞整体）。
  Future<AssignmentLoadResult> fetchAllAssignments(List<Course> courses) async {
    final errors = <String, String>{};
    final results = <Assignment>[];
    const concurrency = 4;
    var index = 0;

    Future<void> worker() async {
      while (true) {
        final i = index++;
        if (i >= courses.length) return;
        final course = courses[i];
        try {
          final list = await fetchAssignmentsForCourse(course);
          results.addAll(list);
        } catch (e) {
          errors[course.id] = e.toString();
        }
        // 课程间节流，降低风控概率
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }

    await Future.wait(List.generate(concurrency.clamp(1, courses.length), (_) => worker()));
    results.sort((a, b) {
      final da = a.dueDate ?? DateTime(9999);
      final db = b.dueDate ?? DateTime(9999);
      return da.compareTo(db);
    });
    return AssignmentLoadResult(assignments: results, courseErrors: errors);
  }

  /// 按需解析某课程作业的 web 详情链接（带 work/list 的动态签名，按课程缓存 2 分钟）。
  /// 同课程并发请求合并为一次，避免重复触发风控。
  Future<String?> _resolveWebDetailUrl(Assignment assignment) async {
    final classId = assignment.classId;
    if (classId.isEmpty) return null;
    final workId = assignment.workId;

    final cached = _detailIndexCache[assignment.courseId];
    if (cached != null && cached.fresh && workId != null) {
      final hit = cached.byWorkId[workId];
      if (hit != null) return hit;
    }

    Map<String, String> map;
    final inflight = _detailIndexInflight[assignment.courseId];
    if (inflight != null) {
      map = await inflight;
    } else {
      final future = _loadDetailIndex(assignment);
      _detailIndexInflight[assignment.courseId] = future;
      try {
        map = await future;
      } finally {
        _detailIndexInflight.remove(assignment.courseId);
      }
    }
    if (workId == null) return null;
    return map[workId];
  }

  Future<Map<String, String>> _loadDetailIndex(Assignment assignment) async {
    final course = Course(
      id: assignment.courseId,
      name: assignment.courseName,
      teacherName: '',
      classId: assignment.classId,
      cpi: assignment.cpi,
      isArchived: false,
    );
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final items = await _fetchViaWeb(course);
        final map = <String, String>{};
        for (final item in items) {
          final wid = item.workId;
          final url = item.detailUrl;
          if (wid != null && url != null) map[wid] = url;
        }
        _detailIndexCache[assignment.courseId] = _DetailIndex(DateTime.now(), map);
        return map;
      } catch (e) {
        debugPrint('[XXT] resolve web detail attempt ${attempt + 1} failed: $e');
        if (e.toString().contains('人机验证') && attempt == 0) {
          await Future<void>.delayed(const Duration(seconds: 2));
          continue;
        }
        break;
      }
    }
    return const {};
  }

  /// 获取作业详情：元数据 + 老师附件 + 我的提交记录与文件。
  Future<AssignmentDetail> fetchAssignmentDetail(Assignment assignment) async {
    var current = assignment;
    String? url;
    var mobilePage = false;

    final webUrl = await _resolveWebDetailUrl(assignment);
    if (webUrl != null && webUrl.isNotEmpty) {
      url = webUrl;
      current = assignment.copyWith(detailUrl: webUrl);
    } else if ((assignment.detailUrl ?? '').isNotEmpty) {
      url = assignment.detailUrl;
      final u = url!;
      mobilePage = u.contains('mooc1-api.chaoxing.com') ||
          u.contains('/android/') ||
          u.contains('/work/phone/');
    }
    if (url == null || url.isEmpty) {
      throw WorkException('该作业暂无可用的详情链接');
    }

    final resp = await http.request(
      url,
      referer: 'https://mooc1.chaoxing.com',
      mobile: mobilePage,
    );
    if (isAntispiderHtml(resp.text)) {
      throw WorkException('触发人机验证，请稍后重试');
    }
    if (resp.text.contains('没有此页面访问权限')) {
      throw WorkException('暂无访问权限（签名为动态生成，请返回列表重新刷新）');
    }
    var detail = parseWorkDetailHtml(resp.text, assignment: current, pageUri: resp.uri);

    final params = WorkUrlParams.fromUri(resp.uri);
    final workId = params.workId ?? assignment.workId;
    final answerId = params.workAnswerId ?? assignment.answerId ?? '';
    final cpi = params.cpi ?? assignment.cpi;
    if (workId == null || workId.isEmpty) {
      debugPrint('[XXT] detail "${assignment.title}": teacherAttachments=${detail.teacherAttachments.length}, '
          'pageSubmissions=${detail.submissions.length}, no workId for records');
      return detail;
    }

    List<SubmissionRecord> records = [];
    try {
      records = await _fetchRecords(
        workId: workId,
        workAnswerId: answerId,
        cpi: cpi,
      );
    } catch (e) {
      debugPrint('[XXT] fetch records failed: $e');
    }

    debugPrint('[XXT] detail "${assignment.title}": teacherAttachments=${detail.teacherAttachments.length}, '
        'pageSubmissions=${detail.submissions.length}, records=${records.length}');

    if (records.isNotEmpty) {
      detail = AssignmentDetail(
        assignment: detail.assignment,
        questionCount: detail.questionCount,
        fullScore: detail.fullScore,
        startTime: detail.startTime,
        deadline: detail.deadline,
        score: detail.score ?? records.first.score,
        teacherAttachments: detail.teacherAttachments,
        submissions: records,
        note: detail.note,
      );
    }
    return detail;
  }

  Future<List<SubmissionRecord>> _fetchRecords({
    required String workId,
    required String workAnswerId,
    required String cpi,
  }) async {
    final listUri = Uri.parse(_recordListUrl).replace(queryParameters: {
      'workId': workId,
      'workAnswerId': workAnswerId,
      'cpi': cpi,
      'ut': 's',
    });
    final listResp = await http.request(listUri.toString(), referer: 'https://mooc1.chaoxing.com');
    if (isAntispiderHtml(listResp.text)) throw WorkException('触发人机验证');
    final records = parseRecordListHtml(listResp.text);

    final enriched = <SubmissionRecord>[];
    for (final record in records.take(10)) {
      try {
        final detailUri = Uri.parse(_recordDetailUrl).replace(queryParameters: {
          'workId': workId,
          'workAnswerId': workAnswerId,
          'cpi': cpi,
          'times': record.times.toString(),
          'isdisplaytable': '0',
          'isWork': 'false',
          'api': '1',
        });
        final detailResp = await http.request(
          detailUri.toString(),
          referer: 'https://mooc1.chaoxing.com',
        );
        final parsed = parseRecordDetailHtml(
          detailResp.text,
          times: record.times,
          baseUri: Uri.parse('https://mooc1.chaoxing.com'),
        );
        enriched.add(SubmissionRecord(
          times: record.times,
          score: parsed.score ?? record.score,
          attachments: parsed.attachments,
          summary: parsed.summary ?? record.summary,
        ));
      } catch (_) {
        enriched.add(record);
      }
    }
    return enriched;
  }

  /// 获取作业作答页表单（题目、选项、提交地址）。
  ///
  /// 已提交作业在截止前可通过查看页的 `modifyAnswer()` 链接进入可编辑的作答页；
  /// 若作业已批改且不可修改，抛出 code 为 `NOT_EDITABLE` 的异常，由调用方切换为只读查看。
  Future<AnswerForm> fetchAnswerForm(Assignment assignment) async {
    final webUrl = await _resolveWebDetailUrl(assignment);
    final url = (webUrl != null && webUrl.isNotEmpty) ? webUrl : assignment.detailUrl;
    if (url == null || url.isEmpty) {
      throw WorkException('该作业没有可用的作答链接');
    }
    var resp = await http.request(url, referer: 'https://mooc1.chaoxing.com');
    if (isAntispiderHtml(resp.text)) {
      throw WorkException('触发人机验证，请稍后重试');
    }

    if (!resp.text.contains('submitForm') || !resp.text.contains('singleQuesId')) {
      // 查看页可能包含「修改答案」入口（modifyAnswer 函数内的 dowork 链接）
      final modifyUrl = extractModifyAnswerUrl(resp.text, resp.uri);
      if (modifyUrl != null) {
        final editResp = await http.request(modifyUrl, referer: 'https://mooc1.chaoxing.com');
        if (!isAntispiderHtml(editResp.text) &&
            editResp.text.contains('submitForm') &&
            editResp.text.contains('singleQuesId')) {
          resp = editResp;
        }
      }
    }

    if (!resp.text.contains('submitForm') || !resp.text.contains('singleQuesId')) {
      throw WorkException('该作业已批改或不可修改，仅可查看上次作答', code: 'NOT_EDITABLE');
    }
    try {
      return parseAnswerFormHtml(resp.text, pageUri: resp.uri);
    } on FormatException catch (e) {
      throw WorkException(e.message);
    }
  }

  /// 从作答页/查看页 HTML 中提取 `modifyAnswer()` 里的 dowork 编辑链接。
  static String? extractModifyAnswerUrl(String htmlText, Uri pageUri) {
    final m = RegExp(
      r'''function\s+modifyAnswer\s*\([^)]*\)\s*\{[\s\S]*?location\.href\s*=\s*["']([^"']+)["']''',
    ).firstMatch(htmlText);
    if (m == null) return null;
    final raw = m.group(1)!.replaceAll('&amp;', '&').trim();
    if (raw.isEmpty) return null;
    try {
      return pageUri.resolve(raw).toString();
    } catch (_) {
      return null;
    }
  }

  /// 获取作业回顾（只读）：题目、我的答案、附件、正确答案。
  Future<AnswerReviewData> fetchAnswerReview(Assignment assignment) async {
    final webUrl = await _resolveWebDetailUrl(assignment);
    final url = (webUrl != null && webUrl.isNotEmpty) ? webUrl : assignment.detailUrl;
    if (url == null || url.isEmpty) {
      throw WorkException('该作业没有可用的详情链接');
    }
    final resp = await http.request(url, referer: 'https://mooc1.chaoxing.com');
    if (isAntispiderHtml(resp.text)) {
      throw WorkException('触发人机验证，请稍后重试');
    }
    if (resp.text.contains('submitForm') && resp.text.contains('singleQuesId')) {
      final form = parseAnswerFormHtml(resp.text, pageUri: resp.uri);
      return _reviewFromForm(form, form.initialDraft, assignment);
    }
    try {
      return parseAnswerReviewHtml(
        resp.text,
        assignment: assignment,
        pageUri: resp.uri,
      );
    } on FormatException catch (e) {
      throw WorkException(e.message);
    }
  }

  AnswerReviewData _reviewFromForm(AnswerForm form, AnswerDraft? draft, Assignment assignment) {
    final items = <AnswerReviewItem>[];
    for (final q in form.questions) {
      final options = q.options.map((o) {
        if (q.isJudgement) {
          return o.labelHtml.isNotEmpty ? o.labelHtml : o.label;
        }
        final label = o.labelHtml.isNotEmpty ? o.labelHtml : o.label;
        return '${o.key}. $label';
      }).toList();

      var answerText = '';
      var answerHtml = '';
      final atts = <Attachment>[];
      if (draft != null) {
        if (q.isSingle || q.isMultiple || q.isJudgement) {
          answerText = draft.choices[q.id] ?? '';
          answerHtml = answerText;
        } else if (q.isCompletion) {
          answerText = (draft.blanks[q.id] ?? const <String>[]).join('  |  ');
          answerHtml = answerText;
        } else if (q.isEssay) {
          answerText = draft.essays[q.id] ?? '';
          answerHtml = answerText;
          for (final a in draft.attachments[q.id] ?? const <AnswerAttachment>[]) {
            atts.add(Attachment(
              name: a.name,
              url: 'https://mooc1.chaoxing.com/mooc-ans/ueditorupload/read'
                  '?objectId=${a.objectId}&fileOriName=${Uri.encodeQueryComponent(a.name)}',
              objectId: a.objectId,
              sizeText: a.size > 0 ? a.sizeText : null,
              source: AttachmentSource.submission,
            ));
          }
        }
      }
      items.add(AnswerReviewItem(
        typeName: q.typeName,
        titleHtml: q.titleHtml.isNotEmpty ? q.titleHtml : q.title,
        titleText: q.title,
        optionHtmls: options,
        myAnswerHtml: answerHtml,
        myAnswerText: answerText,
        attachments: atts,
      ));
    }
    return AnswerReviewData(assignment: assignment, items: items);
  }

  /// 组合作业提交表单字段（纯函数，便于单测）。
  /// [saveOnly] 为 true 时表示暂存草稿（不提交，pyFlag=1）。
  static Map<String, String> buildSubmitFields(
    AnswerForm form,
    AnswerDraft draft, {
    bool saveOnly = false,
  }) {
    final fields = <String, String>{...form.baseFields};
    fields['answerwqbid'] = '${form.questions.map((q) => q.id).join(',')},';
    fields['pyFlag'] = saveOnly ? '1' : '';
    for (final q in form.questions) {
      fields['answertype${q.id}'] = q.typeCode;
      if (q.isSingle || q.isMultiple || q.isJudgement) {
        fields['answer${q.id}'] = draft.choices[q.id] ?? '';
      } else if (q.isCompletion) {
        final blanks = draft.blanks[q.id] ?? const <String>[];
        for (var i = 0; i < q.blankCount; i++) {
          final text = i < blanks.length ? blanks[i] : '';
          fields['answerEditor${q.id}${i + 1}'] = _toEditorHtml(text);
        }
      } else if (q.isEssay) {
        final textHtml = _toEditorHtml(draft.essays[q.id] ?? '');
        final atts = draft.attachments[q.id] ?? const <AnswerAttachment>[];
        fields['answer${q.id}'] = '$textHtml${atts.map((a) => a.toEditorHtml()).join()}';
      }
    }
    return fields;
  }

  /// 提交作业答案（[saveOnly] 为 true 时仅暂存草稿，不提交）。
  Future<String> submitAnswers(
    AnswerForm form,
    AnswerDraft draft, {
    bool saveOnly = false,
  }) async {
    final fields = buildSubmitFields(form, draft, saveOnly: saveOnly);

    var submitUrl = form.actionUrl.isNotEmpty
        ? form.actionUrl
        : 'https://mooc1.chaoxing.com/mooc-ans/work/addStudentWorkNew';
    submitUrl = _appendQuery(submitUrl, {
      'ua': 'pc',
      'formType': 'post',
      'saveStatus': '1',
      'version': '1',
      if (saveOnly) 'pyFlag': '1',
    });

    final resp = await http.request(
      submitUrl,
      method: 'POST',
      form: fields,
      referer: 'https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task',
      headers: {
        'X-Requested-With': 'XMLHttpRequest',
        'Accept': 'application/json, text/javascript, */*; q=0.01',
        'Origin': 'https://mooc1.chaoxing.com',
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
      },
    );
    if (isAntispiderHtml(resp.text)) {
      throw WorkException('触发人机验证，请稍后重试');
    }
    dynamic json;
    try {
      json = jsonDecode(resp.text);
    } catch (_) {
      throw WorkException('提交失败：服务器返回异常');
    }
    if (json is Map && json['status'] == true) {
      final msg = json['msg']?.toString() ?? '';
      return msg.isNotEmpty ? msg : '提交成功';
    }
    final msg = json is Map ? (json['msg'] ?? json['msg2'])?.toString() : null;
    throw WorkException(msg != null && msg.isNotEmpty ? msg : '提交失败');
  }

  /// 上传作答附件到学习通（upload-ans 接口），返回可嵌入答案 HTML 的附件信息。
  Future<AnswerAttachment> uploadAnswerAttachment(
    AnswerForm form,
    String filePath, {
    String? fileName,
    void Function(int sent, int total)? onProgress,
  }) async {
    if (!form.uploadParamsValid) {
      throw WorkException('当前作答页缺少上传参数，无法上传附件');
    }
    final uploadUrl = Uri.parse('https://mooc1.chaoxing.com/upload-ans/ueditorupload/attachment')
        .replace(queryParameters: {
      'uploadtype': form.uploadType.isNotEmpty ? form.uploadType : 'work',
      'source': '1',
      'enc2': form.uploadEnc,
      't': form.uploadTimeStamp,
      'uid': form.uploadUid,
    }).toString();

    final resp = await http.uploadFile(
      uploadUrl,
      filePath: filePath,
      fieldName: 'upfile',
      fileName: fileName,
      referer: 'https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork',
      onProgress: onProgress,
    );
    dynamic json;
    try {
      json = jsonDecode(resp.text);
    } catch (_) {
      throw WorkException('上传失败：服务器返回异常');
    }
    if (json is! Map || json['state'] != 'SUCCESS') {
      final msg = json is Map ? (json['state'] ?? json['msg'])?.toString() : null;
      throw WorkException(msg != null && msg.isNotEmpty ? '上传失败：$msg' : '上传失败');
    }
    final objectId = (json['objectid'] ?? json['objectId'] ?? '').toString().trim();
    if (objectId.isEmpty) {
      throw WorkException('上传失败：未返回 objectid');
    }
    final original = (json['original'] ?? fileName ?? '附件').toString();
    var fileType = (json['fileType'] ?? '').toString();
    if (fileType.startsWith('.')) fileType = fileType.substring(1);
    if (fileType.isEmpty) {
      final idx = original.lastIndexOf('.');
      if (idx >= 0 && idx < original.length - 1) fileType = original.substring(idx + 1);
    }
    final rawSize = json['size'];
    final size = rawSize is num ? rawSize.toInt() : int.tryParse('$rawSize') ?? 0;
    return AnswerAttachment(
      objectId: objectId,
      name: original,
      fileType: fileType.toLowerCase(),
      size: size,
    );
  }

  static String _appendQuery(String url, Map<String, String> params) {
    final uri = Uri.parse(url);
    return uri.replace(queryParameters: {...uri.queryParameters, ...params}).toString();
  }

  /// 编辑器内容以简单 HTML 段落提交（与网页 UEditor 输出保持一致）。
  static String _toEditorHtml(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';
    final escaped = trimmed
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    final paragraphs = escaped
        .split(RegExp(r'\r?\n'))
        .where((p) => p.trim().isNotEmpty)
        .map((p) => '<p>$p</p>')
        .join();
    return paragraphs.isEmpty ? '' : paragraphs;
  }
}

class WorkException implements Exception {
  WorkException(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => message;
}
