import 'package:flutter/foundation.dart';

import '../api/work_service.dart';
import '../models/assignment.dart';
import '../models/course.dart';
import 'session_controller.dart';

/// 作业列表控制器：拉取本学期作业，按完成状态分组。
class AssignmentController extends ChangeNotifier {
  AssignmentController(this.session);

  final SessionController session;

  List<Course> courses = [];
  List<Assignment> assignments = [];
  Map<String, String> courseErrors = {};
  bool loading = false;
  bool enriching = false;
  String? error;
  String? selectedCourseId;
  int _refreshGeneration = 0;

  /// 当前学期信息（仅用于展示；获取失败时为 null）。
  SemesterInfo? semester;

  List<Assignment> get filtered {
    final id = selectedCourseId;
    if (id == null) return assignments;
    return assignments.where((a) => a.courseId == id).toList();
  }

  /// 有过作业的课程（用于课程筛选下拉框）。
  List<Course> get coursesWithAssignments {
    final ids = assignments.map((a) => a.courseId).toSet();
    return courses.where((c) => ids.contains(c.id)).toList();
  }

  /// 未完成且未超时。
  List<Assignment> get pending =>
      filtered.where((a) => !a.isCompleted && !a.isOverdue).toList();

  /// 未完成且已超过截止时间。
  List<Assignment> get overdue =>
      filtered.where((a) => !a.isCompleted && a.isOverdue).toList();

  List<Assignment> get completed => filtered.where((a) => a.isCompleted).toList();

  void selectCourse(String? courseId) {
    selectedCourseId = courseId;
    notifyListeners();
  }

  /// 按 id 查找当前列表中的作业（提交后用于取最新状态）。
  Assignment? findAssignment(String id) {
    for (final a in assignments) {
      if (a.id == id) return a;
    }
    return null;
  }

  Future<void> refresh() async {
    if (loading) return;
    final generation = ++_refreshGeneration;
    loading = true;
    enriching = false;
    error = null;
    notifyListeners();
    try {
      final courseList = await session.courseService.fetchCourses();
      courses = courseList;
      if (selectedCourseId != null && !courses.any((c) => c.id == selectedCourseId)) {
        selectedCourseId = null;
      }
      // 当前学期标签（课表接口，失败不影响列表）
      semester = await session.courseService.fetchSemester();

      // 以作业中心 stu-work 作为「本学期」列表来源；失败时降级为逐课程拉取
      AssignmentLoadResult result;
      try {
        result = await session.workService.fetchCurrentSemesterAssignments(courses);
      } catch (e) {
        debugPrint('[XXT] stu-work list failed: $e; fallback to per-course lists');
        result = await session.workService.fetchAllAssignments(courses);
      }
      assignments = result.assignments;
      courseErrors = result.courseErrors;
      debugPrint('[XXT] semester=${semester?.label ?? '-'}, courses=${courses.length}, '
          'assignments=${assignments.length}, pending=${pending.length}, '
          'overdue=${overdue.length}, completed=${completed.length}, '
          'errors=${courseErrors.length}${courseErrors.isNotEmpty ? ' -> $courseErrors' : ''}');
    } catch (e) {
      error = _friendlyError(e);
      debugPrint('[XXT] refresh error: $e');
    } finally {
      loading = false;
      notifyListeners();
    }
    if (error == null) {
      _enrichOverdue(generation);
    }
  }

  /// 后台补全未完成且缺少截止时间的作业（只抓移动端详情页，速度快且不易触发风控）。
  Future<void> _enrichOverdue(int generation) async {
    final targets = assignments
        .where((a) => !a.isCompleted && a.dueDate == null && !a.isOverdue)
        .toList();
    if (targets.isEmpty) return;
    enriching = true;
    notifyListeners();
    var index = 0;
    var changed = false;
    try {
      Future<void> worker() async {
        while (true) {
          if (generation != _refreshGeneration) return;
          final i = index++;
          if (i >= targets.length) return;
          final target = targets[i];
          try {
            final info = await session.workService.fetchWorkTimeFor(target);
            if (generation == _refreshGeneration && info.end != null) {
              final pos = assignments.indexWhere((a) => a.id == target.id);
              if (pos >= 0 && assignments[pos].dueDate == null) {
                assignments[pos] = assignments[pos].copyWith(
                  dueDate: info.end,
                  startDate: info.start,
                );
                changed = true;
                notifyListeners();
              }
            }
          } catch (_) {}
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }

      await Future.wait(List.generate(3.clamp(1, targets.length), (_) => worker()));
      if (generation == _refreshGeneration && changed) {
        assignments.sort((a, b) {
          final da = a.dueDate ?? DateTime(9999);
          final db = b.dueDate ?? DateTime(9999);
          return da.compareTo(db);
        });
      }
    } finally {
      if (generation == _refreshGeneration) {
        enriching = false;
        debugPrint('[XXT] overdue enrichment done: pending=${pending.length}, '
            'overdue=${overdue.length}, completed=${completed.length}');
        notifyListeners();
      }
    }
  }

  void reset() {
    _refreshGeneration++;
    courses = [];
    assignments = [];
    courseErrors = {};
    error = null;
    selectedCourseId = null;
    semester = null;
    loading = false;
    enriching = false;
    notifyListeners();
  }

  static String _friendlyError(Object e) {
    final msg = e.toString();
    if (msg.contains('NOT_LOGGED_IN') || msg.contains('未登录')) return '登录状态已失效，请重新登录';
    return '加载失败：$msg';
  }
}
