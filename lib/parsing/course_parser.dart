import 'dart:convert';

import '../models/course.dart';

/// 解析 mycourse/backclazzdata 返回的 JSON。
List<Course> parseCoursesFromBackclazzdata(dynamic raw) {
  dynamic json = raw;
  if (json is String) {
    try {
      json = jsonDecode(json);
    } catch (_) {
      return const [];
    }
  }
  if (json is! Map) return const [];
  final channelList = json['channelList'];
  if (channelList is! List) return const [];

  final courses = <Course>[];
  for (final item in channelList) {
    if (item is! Map) continue;
    final channel = Map<String, dynamic>.from(item);
    // 只取课程类型（100000002），过滤文件夹/专题等 channel。
    if ((channel['cataid'] ?? '').toString() != '100000002') continue;
    final contentRaw = channel['content'];
    if (contentRaw is! Map) continue;
    final content = Map<String, dynamic>.from(contentRaw);

    final id = _extractCourseId(content);
    final classId = channel['key']?.toString();
    if (id == null || id.isEmpty || classId == null || classId.isEmpty) continue;

    final teacher = _extractTeacher(content);
    courses.add(Course(
      id: id,
      name: _extractCourseName(content),
      teacherName: teacher,
      classId: classId,
      cpi: channel['cpi']?.toString() ?? '',
      isArchived: (content['isFiled']?.toString() ?? '0') == '1',
    ));
  }
  return courses;
}

String? _extractCourseId(Map<String, dynamic> content) {
  final course = content['course'];
  if (course is List && course.isNotEmpty) {
    final first = course.first;
    if (first is Map) return first['id']?.toString();
  }
  if (course is Map) {
    final data = course['data'];
    if (data is List && data.isNotEmpty) {
      final first = data.first;
      if (first is Map) return first['id']?.toString();
    }
    if (course['id'] != null) return course['id'].toString();
  }
  return null;
}

/// 课程真实名称（content.course.data[0].name），缺失时退回班级名 content.name。
String _extractCourseName(Map<String, dynamic> content) {
  final course = content['course'];
  Map? first;
  if (course is List && course.isNotEmpty && course.first is Map) {
    first = course.first as Map;
  } else if (course is Map) {
    final data = course['data'];
    if (data is List && data.isNotEmpty && data.first is Map) {
      first = data.first as Map;
    }
  }
  final realName = (first?['name'] ?? '').toString().trim();
  if (realName.isNotEmpty) return realName;
  final clsName = (content['name'] ?? '').toString().trim();
  return clsName.isNotEmpty ? clsName : '(未知课程)';
}

String _extractTeacher(Map<String, dynamic> content) {
  final course = content['course'];
  Map? first;
  if (course is List && course.isNotEmpty && course.first is Map) {
    first = course.first as Map;
  } else if (course is Map) {
    final data = course['data'];
    if (data is List && data.isNotEmpty && data.first is Map) {
      first = data.first as Map;
    }
  }
  return (first?['teacherfactor'] ?? '').toString();
}
