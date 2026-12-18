/// 作业列表项。
class Assignment {
  const Assignment({
    required this.id,
    required this.courseId,
    required this.courseName,
    required this.title,
    required this.status,
    this.detailUrl,
    this.deadlineText,
    this.dueDate,
    this.startDate,
    this.workId,
    this.answerId,
    this.classId = '',
    this.cpi = '',
  });

  final String id;
  final String courseId;
  final String courseName;

  /// 所属课程 classId / cpi（用于按需解析 web 详情链接）。
  final String classId;
  final String cpi;

  /// 作业 workId（data1 / detail 链接中的 workId）。
  final String? workId;
  final String? answerId;
  final String title;

  /// 原始状态文本（如 未交/待批阅/已交/已完成/已截止）。
  final String status;

  /// 详情页直链（web 列表接口返回，带独立 enc）。
  final String? detailUrl;

  /// 列表上的截止/剩余时间原文。
  final String? deadlineText;

  /// 解析出的截止时间（尽力而为，可能为空）。
  final DateTime? dueDate;

  /// 解析出的作答开始时间（无截止时间的作业用于时间范围过滤）。
  final DateTime? startDate;

  /// 「最近 6 个月」过滤用的时间锚点：截止时间优先，其次开始时间。
  DateTime? get timeAnchor => dueDate ?? startDate;

  /// 是否已提交/已完成（按「是否已提交」分组）。
  bool get isCompleted => isCompletedStatus(status);

  /// 是否已过截止时间。
  bool get isOverdue {
    if (status.contains('已截止') || status.contains('已过期')) return true;
    final d = dueDate;
    if (d != null && d.isBefore(DateTime.now())) return true;
    return false;
  }

  String get displayStatus {
    final s = status.trim();
    if (s.isEmpty) return '未提交';
    return s;
  }

  Assignment copyWith({
    String? status,
    String? detailUrl,
    String? deadlineText,
    DateTime? dueDate,
    DateTime? startDate,
    String? workId,
    String? answerId,
  }) {
    return Assignment(
      id: id,
      courseId: courseId,
      courseName: courseName,
      title: title,
      status: status ?? this.status,
      detailUrl: detailUrl ?? this.detailUrl,
      deadlineText: deadlineText ?? this.deadlineText,
      dueDate: dueDate ?? this.dueDate,
      startDate: startDate ?? this.startDate,
      workId: workId ?? this.workId,
      answerId: answerId ?? this.answerId,
      classId: classId,
      cpi: cpi,
    );
  }

  @override
  bool operator ==(Object other) => identical(this, other) || (other is Assignment && other.id == id);

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Assignment($id, $courseName, $title, $status)';
}

/// 判断状态文本是否表示“已提交/已完成”。
bool isCompletedStatus(String status) {
  final t = status.trim();
  if (t.isEmpty) return false;
  if (t == '1') return true;
  // “未交/未提交/未做/未完成”等先归为未完成
  if (t.contains('未')) return false;
  const markers = ['已提交', '已完成', '已做', '待批阅', '已批阅', '批阅中', '提交成功', '已交', '已通过', '已出分'];
  return markers.any(t.contains);
}

/// 解析列表上的时间文本，尽力得出截止时间。
DateTime? parseDeadlineText(String? text, {DateTime? now}) {
  if (text == null) return null;
  final t = text.trim();
  if (t.isEmpty) return null;
  final base = now ?? DateTime.now();

  if (t.contains('已截止') || t.contains('已过期') || t.contains('已超时')) {
    return base.subtract(const Duration(minutes: 1));
  }

  // 绝对时间：2024-05-08 23:59 / 2024/5/8 23:59
  final abs = RegExp(r'(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})日?\s*(\d{1,2}):(\d{2})').firstMatch(t);
  if (abs != null) {
    return DateTime(
      int.parse(abs.group(1)!),
      int.parse(abs.group(2)!),
      int.parse(abs.group(3)!),
      int.parse(abs.group(4)!),
      int.parse(abs.group(5)!),
    );
  }

  // 相对时间：剩余2天3小时4分钟
  if (t.contains('剩余') || t.contains('还有')) {
    var totalSeconds = 0;
    int? pick(String unit) {
      final m = RegExp('(\\d+)\\s*$unit').firstMatch(t);
      return m == null ? null : int.parse(m.group(1)!);
    }

    totalSeconds += (pick('周') ?? 0) * 604800;
    totalSeconds += (pick('天') ?? 0) * 86400;
    totalSeconds += (pick('小时') ?? 0) * 3600;
    totalSeconds += (pick('分钟') ?? 0) * 60;
    totalSeconds += (pick('秒') ?? 0);
    if (totalSeconds > 0) return base.add(Duration(seconds: totalSeconds));
  }
  return null;
}
