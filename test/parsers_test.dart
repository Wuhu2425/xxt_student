import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xxt_student/api/auth_service.dart';
import 'package:xxt_student/api/course_service.dart';
import 'package:xxt_student/api/download_service.dart';
import 'package:xxt_student/api/work_service.dart';
import 'package:xxt_student/models/answer_form.dart';
import 'package:xxt_student/models/assignment.dart';
import 'package:xxt_student/models/attachment.dart';
import 'package:xxt_student/models/course.dart';
import 'package:xxt_student/parsing/answer_form_parser.dart';
import 'package:xxt_student/parsing/answer_review_parser.dart';
import 'package:xxt_student/parsing/course_parser.dart';
import 'package:xxt_student/parsing/work_detail_parser.dart';
import 'package:xxt_student/parsing/work_list_parser.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

void main() {
  group('course parser', () {
    test('解析 channelList，过滤非课程 channel 并读取字段', () {
      final json = jsonEncode({
        'channelList': [
          {
            'cataid': '100000002',
            'key': 456,
            'cpi': '789',
            'content': {
              'name': '软件工程',
              'isFiled': 1,
              'course': {
                'data': [
                  {'id': 123, 'teacherfactor': '王老师'}
                ]
              }
            }
          },
          {
            'cataid': '100000017',
            'key': 999,
            'content': {'name': 'folder'},
          },
          {
            'cataid': '100000002',
            'key': 457,
            'cpi': '789',
            'content': {
              'name': '数据结构',
              'isFiled': 0,
              'course': {
                'data': [
                  {'id': 124, 'teacherfactor': '李老师'}
                ]
              }
            }
          }
        ]
      });

      final courses = parseCoursesFromBackclazzdata(json);
      expect(courses, hasLength(2));
      expect(courses[0].id, '123');
      expect(courses[0].name, '软件工程');
      expect(courses[0].teacherName, '王老师');
      expect(courses[0].classId, '456');
      expect(courses[0].cpi, '789');
      expect(courses[0].isArchived, true);
      expect(courses[1].isArchived, false);
    });

    test('非法数据返回空列表', () {
      expect(parseCoursesFromBackclazzdata('not json'), isEmpty);
      expect(parseCoursesFromBackclazzdata({}), isEmpty);
    });
  });

  group('work middle tokens', () {
    test('从隐藏 input 提取 workEnc/openc/enc', () {
      final tokens = parseCourseMiddleHtml(fixture('work_middle.html'));
      expect(tokens.workEnc, 'ENC_WORK_123');
      expect(tokens.openc, 'OPEN_456');
      expect(tokens.enc, 'PAGE_ENC_789');
    });
  });

  group('work list parser', () {
    const course = Course(
      id: '100',
      name: '软件工程',
      teacherName: '王老师',
      classId: '200',
      cpi: '300',
      isArchived: false,
    );

    test('web 列表：标题/状态/详情链接/截止时间', () {
      final items = parseWorkListHtml(
        fixture('work_list.html'),
        course: course,
        baseUri: Uri.parse('https://mooc1.chaoxing.com'),
      );
      expect(items, hasLength(3));

      expect(items[0].title, '实验报告 & 课堂练习');
      expect(items[0].status, '未交');
      expect(items[0].detailUrl, contains('workId=301'));
      expect(items[0].isCompleted, false);
      expect(items[0].dueDate, DateTime(2026, 12, 20, 23, 59));

      expect(items[1].title, '第二章习题');
      expect(items[1].status, '待批阅');
      expect(items[1].isCompleted, true);
      expect(items[1].detailUrl, startsWith('https://mooc1.chaoxing.com/mooc2/work/view'));

      expect(items[2].status, '已截止');
      expect(items[2].isCompleted, false);
      expect(items[2].isOverdue, true);
    });

    test('mobile 列表：data1 id、状态与剩余时间', () {
      final items = parseWorkListHtml(
        fixture('work_list_mobile.html'),
        course: course,
        baseUri: Uri.parse('https://mooc1.chaoxing.com'),
      );
      expect(items, hasLength(2));
      expect(items[0].title, '移动版作业');
      expect(items[0].status, '未做');
      expect(items[0].detailUrl, isNull);
      expect(items[0].workId, '998877');
      expect(items[0].classId, '200');
      expect(items[0].cpi, '300');
      expect(items[0].dueDate, isNotNull);
      expect(items[1].status, '已做');
      expect(items[1].isCompleted, true);
    });

    test('空列表判定', () {
      expect(isWorkListEmpty('<html><body>暂无作业</body></html>'), true);
      expect(isWorkListEmpty(fixture('work_list.html')), false);
    });
  });

  group('作业中心 stu-work 解析', () {
    test('解析未提交/已完成条目、课程映射与剩余时间', () {
      const html = '''
      <ul>
        <li onclick="goTask(this);" data="https://mooc1-api.chaoxing.com/mooc-ans/android/mtaskmsgspecial?taskrefId=500001&msgId=0&courseId=100001&userId=100000001&clazzId=200002&type=work&enc_task=abc">
          <span class="spanImg"><img src="//x/y.png"></span>
          <div role="option">
            <p aria-hidden="true">第17周书面作业</p>
            <span class="status">未提交</span>
            <span aria-hidden="true">《离散数学II...》</span>
            <span class="fr">剩余270小时24分钟</span>
          </div>
        </li>
        <li onclick="goTask(this);" data="https://mooc1-api.chaoxing.com/mooc-ans/android/mtaskmsgspecial?taskrefId=500002&courseId=100001&clazzId=200002&type=work&enc_task=def">
          <div role="option">
            <p>第14周线上练习</p>
            <span aria-hidden="true">已完成</span>
            <span aria-hidden="true">《离散数学II...》</span>
          </div>
        </li>
      </ul>''';
      const course = Course(
        id: '100001',
        name: '测试课程',
        teacherName: '',
        classId: '200002',
        cpi: '300003',
        isArchived: false,
      );
      final items = parseStuWorkHtml(
        html,
        courseById: {'100001': course},
        baseUri: Uri.parse('https://mooc1-api.chaoxing.com'),
        now: DateTime(2026, 12, 17, 10),
      );
      expect(items, hasLength(2));
      expect(items[0].title, '第17周书面作业');
      expect(items[0].status, '未提交');
      expect(items[0].courseName, '测试课程');
      expect(items[0].workId, '500001');
      expect(items[0].classId, '200002');
      expect(items[0].cpi, '300003');
      expect(items[0].dueDate, isNotNull);
      expect(items[0].isCompleted, false);
      expect(items[1].title, '第14周线上练习');
      expect(items[1].status, '已完成');
      expect(items[1].isCompleted, true);
    });
  });

  group('assignment rules', () {
    test('isCompletedStatus 判定', () {
      expect(isCompletedStatus(''), false);
      expect(isCompletedStatus('未提交'), false);
      expect(isCompletedStatus('未做'), false);
      expect(isCompletedStatus('未交'), false);
      expect(isCompletedStatus('已交'), true);
      expect(isCompletedStatus('已提交'), true);
      expect(isCompletedStatus('待批阅'), true);
      expect(isCompletedStatus('已批阅'), true);
      expect(isCompletedStatus('已完成'), true);
      expect(isCompletedStatus('已截止'), false);
      expect(isCompletedStatus('1'), true);
      expect(isCompletedStatus('0'), false);
    });

    test('parseDeadlineText 解析绝对/相对/过期', () {
      final now = DateTime(2026, 5, 8);
      expect(parseDeadlineText('2026-05-08 23:59', now: now), DateTime(2026, 5, 8, 23, 59));
      expect(parseDeadlineText('截止时间：2026-05-09 08:30', now: now), DateTime(2026, 5, 9, 8, 30));
      expect(
        parseDeadlineText('剩余2天3小时', now: now),
        now.add(const Duration(days: 2, hours: 3)),
      );
      expect(parseDeadlineText('已截止', now: now), isNotNull);
      expect(parseDeadlineText('即将截止', now: now), isNull);
    });
  });

  group('work detail parser', () {
    final assignment = Assignment(
      id: '100-301',
      courseId: '100',
      courseName: '软件工程',
      title: '实验报告',
      status: '未交',
      detailUrl: 'https://mooc1.chaoxing.com/mooc2/work/view?courseId=100&classId=200&workId=301&enc=abc',
    );

    test('元数据、老师附件（anchor + objectid）、页面内提交文件', () {
      final detail = parseWorkDetailHtml(
        fixture('work_detail.html'),
        assignment: assignment,
        pageUri: Uri.parse(assignment.detailUrl!),
      );
      expect(detail.questionCount, 5);
      expect(detail.fullScore, 100);
      expect(detail.startTime, '12-01 08:00');
      expect(detail.deadline, '12-20 23:59');
      expect(detail.score, 88.5);

      expect(detail.teacherAttachments, hasLength(2));
      final anchor = detail.teacherAttachments[0];
      expect(anchor.name, '实验要求.docx');
      expect(anchor.objectId, 'OBJ1');
      expect(anchor.source, AttachmentSource.teacher);
      expect(anchor.url, contains('https://mooc1.chaoxing.com/mooc-ans/ueditorupload/read'));

      final iframe = detail.teacherAttachments[1];
      expect(iframe.name, '模板.xlsx');
      expect(iframe.objectId, 'OBJ2');
      expect(iframe.url, contains('objectId=OBJ2'));

      expect(detail.submissions, hasLength(1));
      expect(detail.submissions.first.attachments.single.name, '我的作业.pdf');
      expect(detail.submissions.first.attachments.single.source, AttachmentSource.submission);
    });

    test('待批阅作答页（dowork）textarea 中已提交的附件被识别为我的提交', () {
      const html = '''
      <html><body><form id="submitForm">
        <div class="singleQuesId" data="1001" typeName="简答题">
          <h3 class="mark_name">1. <span class="colorShallow">(简答题)</span><p>请提交报告</p></h3>
          <textarea id="answer1001" name="answer1001">&lt;p&gt;&lt;br&gt;&lt;/p&gt;&lt;div class=&quot;editor-iframe&quot;&gt;&lt;iframe class=&quot;attach-iframe&quot; objectid=&quot;SUB123&quot; filename=&quot;报告.pdf&quot; filetype=&quot;pdf&quot;&gt;&lt;/iframe&gt;&lt;/div&gt;</textarea>
        </div>
      </form></body></html>''';
      final detail = parseWorkDetailHtml(
        html,
        assignment: assignment,
        pageUri: Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork?workId=301'),
      );
      expect(detail.submissions, hasLength(1));
      final att = detail.submissions.single.attachments.single;
      expect(att.objectId, 'SUB123');
      expect(att.name, '报告.pdf');
      expect(att.source, AttachmentSource.submission);
      expect(att.url, contains('objectId=SUB123'));
      expect(detail.teacherAttachments, isEmpty);
    });

    test('从详情 URL 提取参数', () {
      final p = WorkUrlParams.fromUri(Uri.parse(assignment.detailUrl!));
      expect(p.workId, '301');
      expect(p.courseId, '100');
      expect(p.classId, '200');
    });

    test('题干附件（form#submitForm 内 h3.mark_name）归为老师附件而非我的提交', () {
      const html = '''
      <html><body>
        <form id="submitForm">
          <div class="questionLi">
            <h3 class="mark_name colorDeep workTextWrap">
              <iframe class="attach-iframe" objectid="Q1" filename="题干附件.docx"></iframe>
            </h3>
            <dd class="stuAnswerContent"><p>我的文字答案</p></dd>
          </div>
        </form>
      </body></html>''';
      final detail = parseWorkDetailHtml(
        html,
        assignment: assignment,
        pageUri: Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?workId=301'),
      );
      final teacherNames = detail.teacherAttachments.map((e) => e.name).toList();
      expect(teacherNames, contains('题干附件.docx'));
      expect(detail.submissions.expand((s) => s.attachments), isEmpty);
    });

    test('stuAnswerContent 内的附件归为我的提交，同时题干附件仍为老师附件', () {
      const html = '''
      <html><body>
        <form id="submitForm">
          <div class="questionLi">
            <h3 class="mark_name"><iframe class="attach-iframe" objectid="Q1" filename="题干.docx"></iframe></h3>
            <dd class="stuAnswerContent">
              <iframe class="attach-iframe" objectid="S1" filename="我的提交.docx"></iframe>
            </dd>
          </div>
        </form>
      </body></html>''';
      final detail = parseWorkDetailHtml(
        html,
        assignment: assignment,
        pageUri: Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?workId=301'),
      );
      expect(detail.teacherAttachments.map((e) => e.name), ['题干.docx']);
      final subs = detail.submissions.expand((s) => s.attachments).map((e) => e.name).toList();
      expect(subs, ['我的提交.docx']);
    });
  });

  group('详情页截止时间解析（超时判定）', () {
    test('移动端：截止时间 MM-DD HH:mm', () {
      const html = '<html><body><h4>截止时间：12-16 19:31</h4></body></html>';
      expect(
        parseDeadlineFromDetailHtml(html, now: DateTime(2026, 12, 17, 10)),
        DateTime(2026, 12, 16, 19, 31),
      );
    });

    test('web 详情页：作答时间范围取结束时间', () {
      const html = '<html><body><p>作答时间:<em>10-27 11:33</em>至<em>11-30 11:33</em></p></body></html>';
      expect(
        parseDeadlineFromDetailHtml(html, now: DateTime(2026, 12, 17)),
        DateTime(2026, 11, 30, 11, 33),
      );
    });

    test('无年份日期按最近年份补全（跨年）', () {
      const html = '<html><body><h4>截止时间：12-28 09:00</h4></body></html>';
      expect(
        parseDeadlineFromDetailHtml(html, now: DateTime(2026, 1, 3)),
        DateTime(2025, 12, 28, 9, 0),
      );
    });

    test('完整日期与中文日期', () {
      expect(parseDeadlineFromDetailHtml('<div>截止时间：2025-05-01 23:59</div>'), DateTime(2025, 5, 1, 23, 59));
      expect(
        parseDeadlineFromDetailHtml('<div>截止时间：12月16日 19:31</div>', now: DateTime(2026, 12, 17)),
        DateTime(2026, 12, 16, 19, 31),
      );
    });

    test('只有开始时间（未设截止）返回 null', () {
      expect(
        parseDeadlineFromDetailHtml('<html><body><h4>开始时间：12-13 16:23</h4></body></html>'),
        isNull,
      );
    });

    test('isOverdue：未完成且截止时间已过才算超时', () {
      final past = DateTime.now().subtract(const Duration(hours: 1));
      final future = DateTime.now().add(const Duration(hours: 1));
      Assignment make({String status = '未交', DateTime? due}) => Assignment(
            id: '1',
            courseId: 'c',
            courseName: 'n',
            title: 't',
            status: status,
            dueDate: due,
          );
      expect(make(due: past).isOverdue, true);
      expect(make(due: future).isOverdue, false);
      expect(make(due: past, status: '待批阅').isCompleted, true);
      expect(make(status: '已截止').isOverdue, true);
      expect(make().isOverdue, false);
    });
  });

  group('详情页时间范围解析与 6 个月窗口', () {
    test('web 作答时间范围：开始/结束 + 跨年补全', () {
      const html = '<p>作答时间: 2025-11-27 13:05 至 01-11 23:59</p>';
      final t = parseWorkTimeFromDetailHtml(html, now: DateTime(2026, 12, 17));
      expect(t.start, DateTime(2025, 11, 27, 13, 5));
      expect(t.end, DateTime(2026, 1, 11, 23, 59));
      expect(t.anchor, DateTime(2026, 1, 11, 23, 59));
    });

    test('移动端 开始时间 + 截止时间', () {
      const html = '<h4>开始时间：12-13 16:23</h4><h4>截止时间：12-16 19:31</h4>';
      final t = parseWorkTimeFromDetailHtml(html, now: DateTime(2026, 12, 17));
      expect(t.start, DateTime(2026, 12, 13, 16, 23));
      expect(t.end, DateTime(2026, 12, 16, 19, 31));
    });

    test('开始 12-28 截止 01-05 跨年', () {
      const html = '<h4>开始时间：12-28 10:00</h4><h4>截止时间：01-05 23:59</h4>';
      final t = parseWorkTimeFromDetailHtml(html, now: DateTime(2026, 12, 17));
      expect(t.start, DateTime(2026, 12, 28, 10, 0));
      expect(t.end, DateTime(2027, 1, 5, 23, 59));
    });

    test('只有开始时间时 anchor 用开始时间', () {
      final t = parseWorkTimeFromDetailHtml('<h4>开始时间：12-13 16:23</h4>', now: DateTime(2026, 12, 17));
      expect(t.end, isNull);
      expect(t.anchor, DateTime(2026, 12, 13, 16, 23));
    });

    test('本学期起始日兜底估算（课表接口失败时）', () {
      expect(CourseService.currentSemesterStartFallback(DateTime(2026, 12, 17)), DateTime(2026, 8, 1));
      expect(CourseService.currentSemesterStartFallback(DateTime(2026, 1, 10)), DateTime(2025, 8, 1));
      expect(CourseService.currentSemesterStartFallback(DateTime(2026, 3, 10)), DateTime(2026, 2, 1));
    });

    test('旧学期日期不再被误判为未来（06-13 解析为当年 2026）', () {
      const html = '<p>作答时间: 06-01 09:15 至 06-13 12:15</p>';
      final t = parseWorkTimeFromDetailHtml(html, now: DateTime(2026, 12, 17));
      expect(t.start, DateTime(2026, 6, 1, 9, 15));
      expect(t.end, DateTime(2026, 6, 13, 12, 15));
      expect(t.end!.isBefore(DateTime(2026, 8, 1)), true);
    });
  });

  group('作答页表单解析与提交字段', () {
    const sampleHtml = '''
    <html><body>
      <form action="/mooc-ans/work/addStudentWorkNewWeb?_classId=1&courseid=2&token=tok" method="post" id="submitForm" name="submitForm">
        <input type="hidden" id="courseId" name="courseId" value="2" />
        <input type="hidden" id="classId" name="classId" value="1" />
        <input type="hidden" id="workId" name="workRelationId" value="99" />
        <input type="hidden" id="answerId" name="workAnswerId" value="88" />
        <input type="hidden" id="pyFlag" name="pyFlag" value="" />
        <input type="hidden" id="questionIds" name="answerwqbid" value="" />
        <input type="hidden" name="randomOptions" value="false"/>
        <input type="hidden" id="uploadEnc" value="ENC123" />
        <input type="hidden" id="uploadTimeStamp" value="1700000000000" />
        <input type="hidden" id="userId" value="100000001" />
        <input type="hidden" id="uploadtype" value="work" />
        <div class="questionLi singleQuesId" typeName="单选题" data="1001">
          <h3 class="mark_name">1. <span>(单选题)</span><p>1+1=?</p></h3>
          <input type="hidden" name="answertype1001" value="0" />
          <input type="hidden" name="answer1001" value="" />
          <div class="answerBg" qid="1001" qtype="0"><span class="num_option" data="A">A</span><div class="answer_p"><p>1</p></div></div>
          <div class="answerBg" qid="1001" qtype="0"><span class="num_option" data="B">B</span><div class="answer_p"><p>2</p></div></div>
        </div>
        <div class="questionLi singleQuesId" typeName="填空题" data="1002">
          <h3 class="mark_name">2. <span>(填空题)</span><p>填空一 和 填空二</p></h3>
          <input type="hidden" name="answertype1002" value="2" />
          <input type="hidden" name="tiankongsize1002" value="2">
          <textarea name="answerEditor10021"></textarea>
          <textarea name="answerEditor10022"></textarea>
        </div>
        <div class="questionLi singleQuesId" typeName="判断题" data="1003">
          <h3 class="mark_name">3. <span>(判断题)</span><p>这是对的</p></h3>
          <input type="hidden" name="answertype1003" value="3" />
          <input type="hidden" name="answer1003" value="" />
          <div class="answerBg" qid="1003" qtype="3"><span class="num_option" data="true">A</span><div class="answer_p"><p>对</p></div></div>
          <div class="answerBg" qid="1003" qtype="3"><span class="num_option" data="false">B</span><div class="answer_p"><p>错</p></div></div>
        </div>
        <div class="questionLi singleQuesId" typeName="简答题" data="1004">
          <h3 class="mark_name">4. <span>(简答题)</span><p>请简述</p></h3>
          <input type="hidden" name="answertype1004" value="4" />
          <input type="hidden" name="answer1004" value="" />
        </div>
        <div class="questionLi singleQuesId" typeName="连线题" data="1005">
          <h3 class="mark_name">5. <span>(连线题)</span><p>连线</p></h3>
          <input type="hidden" name="answertype1005" value="11" />
        </div>
      </form>
    </body></html>''';

    test('解析表单 action、隐藏字段与题目结构', () {
      final form = parseAnswerFormHtml(
        sampleHtml,
        pageUri: Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork?courseId=2'),
      );
      expect(form.actionUrl, startsWith('https://mooc1.chaoxing.com/mooc-ans/work/addStudentWorkNewWeb?'));
      expect(form.actionUrl, contains('token=tok'));
      expect(form.baseFields['courseId'], '2');
      expect(form.baseFields['workRelationId'], '99');
      expect(form.baseFields.containsKey('answerwqbid'), isFalse);
      expect(form.baseFields.containsKey('answer1001'), isFalse);
      expect(form.baseFields.containsKey('answertype1001'), isFalse);
      expect(form.uploadEnc, 'ENC123');
      expect(form.uploadTimeStamp, '1700000000000');
      expect(form.uploadUid, '100000001');
      expect(form.uploadType, 'work');
      expect(form.uploadParamsValid, isTrue);

      expect(form.questions, hasLength(5));
      final single = form.questions[0];
      expect(single.id, '1001');
      expect(single.typeCode, '0');
      expect(single.typeName, '单选题');
      expect(single.title, '1+1=?');
      expect(single.options.map((o) => o.key), ['A', 'B']);
      expect(single.options.map((o) => o.label), ['1', '2']);
      expect(single.isSupported, true);

      final completion = form.questions[1];
      expect(completion.typeCode, '2');
      expect(completion.blankCount, 2);
      expect(completion.isCompletion, true);

      final judgement = form.questions[2];
      expect(judgement.typeCode, '3');
      expect(judgement.isJudgement, true);
      expect(judgement.options.map((o) => o.key), ['true', 'false']);
      expect(judgement.options.map((o) => o.label), ['对', '错']);

      final essay = form.questions[3];
      expect(essay.isEssay, true);
      expect(essay.title, '请简述');

      expect(form.unsupportedQuestions.map((q) => q.id), ['1005']);
    });

    test('题干与选项保留图片 HTML（去除题号/题型标签）', () {
      const html = '''
      <form id="submitForm" action="/x">
        <div class="singleQuesId" typeName="单选题" data="2001">
          <h3 class="mark_name">1. <span class="colorShallow">(单选题)</span><p>看图 <img src="https://p.ananas.chaoxing.com/star3/origin/a.png" width="320"></p></h3>
          <input type="hidden" name="answertype2001" value="0" />
          <div class="answerBg"><span class="num_option" data="A">A</span><div class="answer_p"><p>选项 <img src="//p.ananas.chaoxing.com/star3/origin/b.png"></p></div></div>
        </div>
      </form>''';
      final form = parseAnswerFormHtml(
        html,
        pageUri: Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork'),
      );
      final q = form.questions.single;
      expect(q.titleHtml, contains('<img'));
      expect(q.titleHtml, contains('a.png'));
      expect(q.titleHtml, isNot(contains('colorShallow')));
      expect(q.titleHtml, isNot(contains('(单选题)')));
      expect(q.title, '看图');
      expect(q.options.single.labelHtml, contains('b.png'));
      expect(q.options.single.label, '选项');
    });

    test('组合提交字段：选择/判断/填空/简答', () {
      final form = parseAnswerFormHtml(
        sampleHtml,
        pageUri: Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork?courseId=2'),
      );
      final draft = AnswerDraft()
        ..choices['1001'] = 'B'
        ..choices['1003'] = 'true'
        ..blanks['1002'] = ['甲', '乙']
        ..essays['1004'] = '第一行\n第二行';
      final fields = WorkService.buildSubmitFields(form, draft);
      expect(fields['answerwqbid'], '1001,1002,1003,1004,1005,');
      expect(fields['pyFlag'], '');
      expect(fields['answertype1001'], '0');
      expect(fields['answer1001'], 'B');
      expect(fields['answertype1002'], '2');
      expect(fields['answerEditor10021'], '<p>甲</p>');
      expect(fields['answerEditor10022'], '<p>乙</p>');
      expect(fields['answertype1003'], '3');
      expect(fields['answer1003'], 'true');
      expect(fields['answertype1004'], '4');
      expect(fields['answer1004'], '<p>第一行</p><p>第二行</p>');
    });

    test('简答附件：iframe 片段与图片片段', () {
      final form = parseAnswerFormHtml(
        sampleHtml,
        pageUri: Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork?courseId=2'),
      );
      final doc = const AnswerAttachment(
        objectId: 'OBJ1',
        name: '报告.docx',
        fileType: 'docx',
        size: 2048,
      );
      final img = const AnswerAttachment(
        objectId: 'OBJ2',
        name: '图.png',
        fileType: 'png',
        size: 100,
      );
      expect(doc.isImage, false);
      expect(doc.toEditorHtml(), contains('class="attach-iframe"'));
      expect(doc.toEditorHtml(), contains('objectid="OBJ1"'));
      expect(doc.toEditorHtml(), contains('filename="报告.docx"'));
      expect(doc.toEditorHtml(), contains('filetype="docx"'));
      expect(img.isImage, true);
      expect(
        img.toEditorHtml(),
        '<img class="ans-ued-img" src="https://p.ananas.chaoxing.com/star4/OBJ2/origin.png">',
      );

      final draft = AnswerDraft()
        ..essays['1004'] = '我的答案'
        ..attachments['1004'] = [doc, img];
      final fields = WorkService.buildSubmitFields(form, draft);
      expect(fields['answer1004'], contains('<p>我的答案</p>'));
      expect(fields['answer1004'], contains('objectid="OBJ1"'));
      expect(fields['answer1004'], contains('ans-ued-img'));
    });

    test('题型 9 / 10 按填空题处理并可提交（暂存 pyFlag=1）', () {
      const html = '''
      <form id="submitForm" action="/mooc-ans/work/addStudentWorkNewWeb?token=t">
        <div class="singleQuesId" typeName="填空题" data="3001">
          <h3 class="mark_name">1. <span class="colorShallow">(填空题)</span><p>空题一</p></h3>
          <input type="hidden" name="answertype3001" value="9" />
          <input type="hidden" name="tiankongsize3001" value="2">
          <textarea name="answerEditor30011"></textarea>
          <textarea name="answerEditor30012"></textarea>
        </div>
        <div class="singleQuesId" typeName="填空题" data="3002">
          <h3 class="mark_name">2. <span class="colorShallow">(填空题)</span><p>空题二</p></h3>
          <input type="hidden" name="answertype3002" value="10" />
          <input type="hidden" name="tiankongsize3002" value="1">
          <textarea name="answerEditor30021"></textarea>
        </div>
      </form>''';
      final form = parseAnswerFormHtml(
        html,
        pageUri: Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork'),
      );
      expect(form.unsupportedQuestions, isEmpty);
      expect(form.questions[0].isCompletion, true);
      expect(form.questions[0].blankCount, 2);
      expect(form.questions[1].isCompletion, true);
      expect(form.questions[1].blankCount, 1);

      final draft = AnswerDraft()
        ..blanks['3001'] = ['甲', '乙']
        ..blanks['3002'] = ['丙'];
      final fields = WorkService.buildSubmitFields(form, draft);
      expect(fields['answertype3001'], '9');
      expect(fields['answerEditor30011'], '<p>甲</p>');
      expect(fields['answerEditor30012'], '<p>乙</p>');
      expect(fields['answertype3002'], '10');
      expect(fields['answerEditor30021'], '<p>丙</p>');
      expect(fields['pyFlag'], '');

      final saved = WorkService.buildSubmitFields(form, draft, saveOnly: true);
      expect(saved['pyFlag'], '1');
    });

    test('解析页面中已暂存/已保存的作答用于回填（选择/填空/简答+附件）', () {
      const html = '''
      <form id="submitForm" action="/x">
        <div class="singleQuesId" typeName="单选题" data="1001">
          <h3 class="mark_name">1. <span class="colorShallow">(单选题)</span><p>选择</p></h3>
          <input type="hidden" name="answertype1001" value="0" />
          <input type="hidden" name="answer1001" value="B" />
          <div class="answerBg"><span class="num_option" data="A">A</span><div class="answer_p"><p>甲</p></div></div>
          <div class="answerBg"><span class="num_option" data="B">B</span><div class="answer_p"><p>乙</p></div></div>
        </div>
        <div class="singleQuesId" typeName="填空题" data="1002">
          <h3 class="mark_name">2. <span class="colorShallow">(填空题)</span><p>填空</p></h3>
          <input type="hidden" name="answertype1002" value="9" />
          <input type="hidden" name="tiankongsize1002" value="2">
          <textarea name="answerEditor10021">&lt;p&gt;甲&lt;/p&gt;</textarea>
          <textarea name="answerEditor10022">乙</textarea>
        </div>
        <div class="singleQuesId" typeName="简答题" data="1004">
          <h3 class="mark_name">3. <span class="colorShallow">(简答题)</span><p>简答</p></h3>
          <input type="hidden" name="answertype1004" value="4" />
          <textarea id="answer1004" name="answer1004">&lt;p&gt;我的答案&lt;/p&gt;&lt;div class=&quot;editor-iframe&quot;&gt;&lt;iframe objectid=&quot;SUB9&quot; filename=&quot;附件.pdf&quot; filetype=&quot;pdf&quot; filesize=&quot;1.00K&quot;&gt;&lt;/iframe&gt;&lt;/div&gt;</textarea>
        </div>
      </form>''';
      final form = parseAnswerFormHtml(
        html,
        pageUri: Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork'),
      );
      final draft = form.initialDraft!;
      expect(draft.choices['1001'], 'B');
      expect(draft.blanks['1002'], ['甲', '乙']);
      expect(draft.essays['1004'], '我的答案');
      final att = draft.attachments['1004']!.single;
      expect(att.objectId, 'SUB9');
      expect(att.name, '附件.pdf');
      expect(att.fileType, 'pdf');
      expect(att.size, 1024);
    });
  });

  group('查看回答与修改答案', () {
    final assignment = Assignment(
      id: '100-301',
      courseId: '100',
      courseName: '测试课程',
      title: '测试作业',
      status: '已完成',
    );

    test('解析查看页：题目、选项、我的答案、附件与正确答案', () {
      const html = '''
      <html><body>
        <div class="marBom60 questionLi singleQuesId" data="405785311">
          <div class="aiArea"><div class="aiAreaContent">
            <h3 class="mark_name colorDeep">1. <span class="colorShallow">(单选题)</span><span class="qtContent workTextWrap"><p>1+1=?</p></span></h3>
            <ul class="mark_letter colorDeep qtDetail"><li>A. <p>1</p></li><li>B. <p>2</p></li></ul>
            <div class="mark_answer"><div class="mark_key clearfix">
              <span><i>我的答案:</i><span class="stuAnswerContent">B</span></span>
              <span><i>正确答案:</i><span class="rightAnswerContent workTextWrap">B</span></span>
            </div></div>
          </div></div>
        </div>
        <div class="marBom60 questionLi singleQuesId" data="405785134">
          <div class="aiArea"><div class="aiAreaContent">
            <h3 class="mark_name colorDeep">2. <span class="colorShallow">(简答题)</span><span class="qtContent workTextWrap"><p>请提交报告</p></span></h3>
            <div class="mark_answer"><div class="mark_answer_key pad0"><dl class="mark_fill">
              <dt><i>我的答案：</i></dt>
              <dd class="textwrap stuAnswerContent"><p>我的文字答案</p><div class="editor-iframe"><iframe class="attach-iframe" objectid="SUB1" filename="报告.pdf" filetype="pdf"></iframe></div></dd>
            </dl></div></div>
          </div></div>
        </div>
      </body></html>''';
      final data = parseAnswerReviewHtml(
        html,
        assignment: assignment,
        pageUri: Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/view'),
      );
      expect(data.items, hasLength(2));
      final q1 = data.items[0];
      expect(q1.typeName, '单选题');
      expect(q1.titleText, '1+1=?');
      expect(q1.optionHtmls, hasLength(2));
      expect(q1.myAnswerText, 'B');
      expect(q1.correctAnswerText, 'B');
      final q2 = data.items[1];
      expect(q2.typeName, '简答题');
      expect(q2.myAnswerText, contains('我的文字答案'));
      expect(q2.attachments.single.name, '报告.pdf');
      expect(q2.attachments.single.objectId, 'SUB1');
    });

    test('extractModifyAnswerUrl 从 modifyAnswer 提取 dowork 编辑地址', () {
      const html = '''
      <script>
      function modifyAnswer() {
        location.href = "/mooc-ans/mooc2/work/dowork?courseId=100001&classId=200002&cpi=300003&workId=123&answerId=456&enc=abc";
      }
      </script>''';
      final url = WorkService.extractModifyAnswerUrl(
        html,
        Uri.parse('https://mooc1.chaoxing.com/mooc-ans/mooc2/work/view?x=1'),
      );
      expect(url, 'https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork?courseId=100001&classId=200002&cpi=300003&workId=123&answerId=456&enc=abc');
      expect(WorkService.extractModifyAnswerUrl('<html></html>', Uri.parse('https://mooc1.chaoxing.com/')), isNull);
    });

    test('AnswerAttachment.previewUrl 图片预览地址', () {
      const img = AnswerAttachment(objectId: 'abc123', name: 'a.png', fileType: 'png', size: 10);
      expect(img.previewUrl, 'https://p.ananas.chaoxing.com/star4/abc123/origin.png');
    });
  });

  group('record parser', () {
    test('提交记录列表', () {
      final records = parseRecordListHtml(fixture('record_list.html'));
      expect(records, hasLength(2));
      expect(records[0].times, 2);
      expect(records[0].score, 92.5);
      expect(records[1].times, 1);
      expect(records[1].score, 85);
    });

    test('提交记录详情', () {
      final record = parseRecordDetailHtml(
        fixture('record_detail.html'),
        times: 2,
        baseUri: Uri.parse('https://mooc1.chaoxing.com'),
      );
      expect(record.score, 92.5);
      expect(record.attachments, hasLength(1));
      expect(record.attachments.single.objectId, 'SUB1');
      expect(record.summary, contains('ABCD'));
    });
  });

  group('content-disposition 文件名', () {
    test('filename* 编码', () {
      final raw = "attachment; filename*=UTF-8''%E6%8A%A5%E5%91%8A.docx";
      expect(parseContentDispositionFilename(raw), '报告.docx');
    });

    test('普通 filename', () {
      expect(parseContentDispositionFilename('attachment; filename="abc.pdf"'), 'abc.pdf');
      expect(parseContentDispositionFilename(null), isNull);
    });

    test('裸 UTF-8 字节被按 latin1 解码', () {
      final rawLatin1 = latin1.decode(utf8.encode('中文.pdf'));
      expect(parseContentDispositionFilename('attachment; filename="$rawLatin1"'), '中文.pdf');
    });
  });

  group('预览页下载链接提取', () {
    test('从 btnDown 锚点提取 CDN 下载地址', () {
      const html = '''
      <body>
        <a class="btnDown" href="https://d0.cldisk.com/download/a27c4c24?at_=1&ak_=2&ad_=3&fn=test.pptx"><span>下载</span></a>
      </body>''';
      expect(
        extractViewerDownloadUrl(html, Uri.parse('https://mooc1.chaoxing.com/mooc-ans/ueditorupload/read?objectId=a27c4c24')),
        'https://d0.cldisk.com/download/a27c4c24?at_=1&ak_=2&ad_=3&fn=test.pptx',
      );
    });

    test('相对下载链接按 baseUri 解析，无链接返回 null', () {
      const html = '<a href="/download/abc" class="btnDown">下载</a>';
      expect(
        extractViewerDownloadUrl(html, Uri.parse('https://mooc1.chaoxing.com/x/y')),
        'https://mooc1.chaoxing.com/download/abc',
      );
      expect(extractViewerDownloadUrl('<html>没有下载</html>', Uri.parse('https://mooc1.chaoxing.com')), isNull);
    });
  });

  group('密码加密', () {
    test('AES-128-CBC/PKCS7 + base64，16 字节对齐', () {
      final encrypted = AuthService.encryptField('123456');
      final bytes = base64Decode(encrypted);
      expect(bytes.length % 16, 0);
      expect(bytes.length, 16);
      // 固定 key/iv，结果确定
      expect(AuthService.encryptField('123456'), encrypted);
      expect(AuthService.encryptField('1234567890123456').length, greaterThan(encrypted.length));
    });
  });
}
