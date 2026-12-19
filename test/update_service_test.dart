import 'package:flutter_test/flutter_test.dart';
import 'package:xxt_student/api/update_service.dart';

void main() {
  group('版本比较', () {
    test('compareVersions 语义化比较', () {
      expect(UpdateService.compareVersions('1.0.0', '1.0.1'), lessThan(0));
      expect(UpdateService.compareVersions('v1.2.0', '1.10.0'), lessThan(0));
      expect(UpdateService.compareVersions('2.0', '1.9.9'), greaterThan(0));
      expect(UpdateService.compareVersions('1.0.0', '1.0.0'), 0);
      expect(UpdateService.compareVersions('v1.0.0-beta+1', '1.0.0'), 0);
      expect(UpdateService.compareVersions('1.0.0', '1.0'), 0);
    });

    test('normalizeVersion 去前缀与后缀', () {
      expect(UpdateService.normalizeVersion('v1.2.3'), '1.2.3');
      expect(UpdateService.normalizeVersion('V1.2.3-beta'), '1.2.3');
      expect(UpdateService.normalizeVersion(' 1.2.3+4 '), '1.2.3');
    });
  });

  group('解析 GitHub Release', () {
    test('parseLatestRelease 提取版本、说明、下载链接与资源', () {
      final map = <String, dynamic>{
        'tag_name': 'v1.0.1',
        'name': 'v1.0.1',
        'body': '## 更新\n- 修复 bug',
        'html_url': 'https://github.com/Wuhu2425/xxt_student/releases/tag/v1.0.1',
        'assets': [
          {
            'name': 'xxt_student-1.0.1-android.apk',
            'browser_download_url': 'https://example.com/a.apk',
            'size': 123,
          },
          {'name': ''},
        ],
      };
      final info = UpdateService.parseLatestRelease(map);
      expect(info.tagName, 'v1.0.1');
      expect(info.version, '1.0.1');
      expect(info.notes, contains('修复 bug'));
      expect(info.releaseUrl, contains('/releases/tag/v1.0.1'));
      expect(info.assets, hasLength(1));
      expect(info.assets.single.name, 'xxt_student-1.0.1-android.apk');
      expect(info.assets.single.downloadUrl, 'https://example.com/a.apk');
      expect(info.assets.single.size, 123);
    });

    test('缺失字段时使用兜底值', () {
      final info = UpdateService.parseLatestRelease({});
      expect(info.version, '');
      expect(info.releaseUrl, contains('/releases'));
      expect(info.assets, isEmpty);
    });
  });
}
