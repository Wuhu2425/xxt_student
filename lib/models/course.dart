/// 超星课程（来自 mycourse/backclazzdata 的 channel）。
class Course {
  const Course({
    required this.id,
    required this.name,
    required this.teacherName,
    required this.classId,
    required this.cpi,
    required this.isArchived,
  });

  /// courseId
  final String id;
  final String name;
  final String teacherName;

  /// classId（channel.key）
  final String classId;
  final String cpi;
  final bool isArchived;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is Course && other.id == id && other.classId == classId);

  @override
  int get hashCode => Object.hash(id, classId);
}

/// 当前学期信息（来自课表接口 getMyLessons）。
class SemesterInfo {
  const SemesterInfo({required this.schoolYear, required this.semester, required this.start});

  /// 学年起始年（如 2026 表示 2026-2027 学年）。
  final int schoolYear;

  /// 第几学期（1 或 2）。
  final int semester;

  /// 本学期开学日期（第一周起始日）。
  final DateTime start;

  String get label => '$schoolYear-${schoolYear + 1}学年 第$semester学期';
}
