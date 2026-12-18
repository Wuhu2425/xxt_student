import '../core/chaoxing_http.dart';
import '../models/course.dart';
import '../parsing/course_parser.dart';

/// 课程服务。
class CourseService {
  CourseService(this.http);

  final ChaoxingHttp http;

  static const String _courseListUrl =
      'https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&mcode=&rss=1';
  static const String _scheduleUrl = 'https://kb.chaoxing.com/pc/curriculum/getMyLessons';

  Future<List<Course>> fetchCourses() async {
    final resp = await http.request(
      _courseListUrl,
      mobile: true,
      referer: 'https://i.chaoxing.com',
    );
    if (!resp.isSuccess) {
      throw HttpRequestException('获取课程列表失败（HTTP ${resp.statusCode}）');
    }
    return parseCoursesFromBackclazzdata(resp.text);
  }

  /// 获取当前学期信息（学年/学期/开学日期）。失败返回 null，由调用方走兜底。
  Future<SemesterInfo?> fetchSemester() async {
    try {
      final resp = await http.postForm(
        _scheduleUrl,
        form: const {},
        mobile: true,
        referer: 'https://i.chaoxing.com',
      );
      if (!resp.isSuccess) return null;
      dynamic json;
      try {
        json = resp.json;
      } catch (_) {
        return null;
      }
      if (json is! Map) return null;
      final data = json['data'];
      if (data is! Map) return null;
      final cur = data['curriculum'];
      if (cur is! Map) return null;

      final now = DateTime.now();
      final schoolYear = int.tryParse('${cur['schoolYear'] ?? ''}') ?? now.year;
      final semester = int.tryParse('${cur['semester'] ?? ''}') ?? 1;
      final raw = cur['firstWeekDateReal'] ?? cur['firstWeekDate'];
      DateTime? start;
      if (raw is num) {
        final ms = raw > 100000000000 ? raw.toInt() : raw.toInt() * 1000;
        final dt = DateTime.fromMillisecondsSinceEpoch(ms);
        start = DateTime(dt.year, dt.month, dt.day);
      }
      if (start == null) return null;
      return SemesterInfo(schoolYear: schoolYear, semester: semester, start: start);
    } catch (_) {
      return null;
    }
  }

  /// 课表接口不可用时，按日期粗略估算本学期起始日。
  static DateTime currentSemesterStartFallback([DateTime? now]) {
    final n = now ?? DateTime.now();
    if (n.month >= 8) return DateTime(n.year, 8, 1);
    if (n.month == 1) return DateTime(n.year - 1, 8, 1);
    return DateTime(n.year, 2, 1);
  }
}
