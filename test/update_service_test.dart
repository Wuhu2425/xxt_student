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

    test('按平台选择对应安装包与下载直链', () {
      final info = UpdateService.parseLatestRelease({
        'tag_name': 'v1.0.2',
        'html_url': 'https://github.com/Wuhu2425/xxt_student/releases/tag/v1.0.2',
        'assets': [
          {
            'name': 'xxt_student-1.0.2-android.apk',
            'browser_download_url': 'https://example.com/xxt_student-1.0.2-android.apk',
            'size': 1,
          },
          {
            'name': 'xxt_student-1.0.2-macos.dmg',
            'browser_download_url': 'https://example.com/xxt_student-1.0.2-macos.dmg',
            'size': 2,
          },
          {
            'name': 'xxt_student-1.0.2-windows-setup.exe',
            'browser_download_url': 'https://example.com/xxt_student-1.0.2-windows-setup.exe',
            'size': 3,
          },
        ],
      });
      expect(UpdateService.pickAssetForPlatform(info, platform: 'android')?.name,
          'xxt_student-1.0.2-android.apk');
      expect(UpdateService.pickAssetForPlatform(info, platform: 'macos')?.name,
          'xxt_student-1.0.2-macos.dmg');
      expect(UpdateService.pickAssetForPlatform(info, platform: 'windows')?.name,
          'xxt_student-1.0.2-windows-setup.exe');
      expect(UpdateService.pickAssetForPlatform(info, platform: 'ios'), isNull);
      expect(
        UpdateService.resolveDownloadUrl(info, platform: 'android'),
        'https://example.com/xxt_student-1.0.2-android.apk',
      );
      expect(
        UpdateService.resolveDownloadUrl(info, platform: 'ios'),
        'https://github.com/Wuhu2425/xxt_student/releases/tag/v1.0.2',
      );
    });
  });

  group('GitHub 网页兜底解析', () {
    test('parseLatestTagFromLocation 从重定向地址提取 tag', () {
      expect(
        UpdateService.parseLatestTagFromLocation(
            'https://github.com/Wuhu2425/xxt_student/releases/tag/v1.0.3'),
        'v1.0.3',
      );
      expect(
        UpdateService.parseLatestTagFromLocation(
            '/Wuhu2425/xxt_student/releases/tag/v1.0.3?foo=bar'),
        'v1.0.3',
      );
      expect(
        UpdateService.parseLatestTagFromLocation(
            'https://github.com/Wuhu2425/xxt_student/releases/tag/v1.0.3-beta'),
        'v1.0.3-beta',
      );
      expect(UpdateService.parseLatestTagFromLocation(null), isNull);
      expect(UpdateService.parseLatestTagFromLocation(''), isNull);
      expect(
        UpdateService.parseLatestTagFromLocation(
            'https://github.com/Wuhu2425/xxt_student/releases'),
        isNull,
      );
    });

    test('parseExpandedAssetsHtml 提取安装包链接并去重', () {
      const html = '''
<div class="Box-row">
  <a href="/Wuhu2425/xxt_student/releases/download/v1.0.3/xxt_student-1.0.3-android.apk" rel="nofollow">apk</a>
</div>
<div class="Box-row">
  <a href="/Wuhu2425/xxt_student/releases/download/v1.0.3/xxt_student-1.0.3-macos.dmg" rel="nofollow">dmg</a>
</div>
<div class="Box-row">
  <a href="/Wuhu2425/xxt_student/releases/download/v1.0.3/xxt_student-1.0.3-android.apk">dup</a>
</div>
<a href="https://example.com/other">other</a>
''';
      final assets = UpdateService.parseExpandedAssetsHtml(html);
      expect(assets, hasLength(2));
      expect(assets[0].name, 'xxt_student-1.0.3-android.apk');
      expect(assets[0].downloadUrl,
          'https://github.com/Wuhu2425/xxt_student/releases/download/v1.0.3/xxt_student-1.0.3-android.apk');
      expect(assets[1].name, 'xxt_student-1.0.3-macos.dmg');
      expect(assets[1].downloadUrl,
          'https://github.com/Wuhu2425/xxt_student/releases/download/v1.0.3/xxt_student-1.0.3-macos.dmg');

      final info = UpdateInfo(
        tagName: 'v1.0.3',
        version: '1.0.3',
        title: 'v1.0.3',
        notes: '',
        releaseUrl: 'https://github.com/Wuhu2425/xxt_student/releases/tag/v1.0.3',
        assets: assets,
      );
      expect(UpdateService.resolveDownloadUrl(info, platform: 'android'),
          assets[0].downloadUrl);
      expect(UpdateService.resolveDownloadUrl(info, platform: 'macos'),
          assets[1].downloadUrl);
      // 没有 Windows 资源时回退到 Release 页面
      expect(UpdateService.resolveDownloadUrl(info, platform: 'windows'),
          info.releaseUrl);
    });

    test('parseReleaseNotesHtml 提取更新说明纯文本', () {
      const html = '''
<html><body>
<div class="release-body">
  <div data-pjax="true" data-test-selector="body-content" class="markdown-body tmp-my-3">
    <h2>更新内容</h2>
    <ul>
      <li>修复检查更新 HTTP 403</li>
      <li>API 限流时改用页面兜底</li>
    </ul>
    <p>下载对应平台安装包即可。</p>
  </div>
</div>
</body></html>
''';
      final notes = UpdateService.parseReleaseNotesHtml(html);
      expect(notes, contains('更新内容'));
      expect(notes, contains('修复检查更新 HTTP 403'));
      expect(notes, contains('API 限流时改用页面兜底'));
      expect(notes, contains('下载对应平台安装包即可'));
      expect(notes, isNot(contains('data-test-selector')));
      expect(notes.split('\n').length, greaterThanOrEqualTo(4));
    });

    test('页面无更新说明时返回空字符串', () {
      expect(UpdateService.parseReleaseNotesHtml(''), '');
      expect(UpdateService.parseReleaseNotesHtml('<html><body>no notes</body></html>'), '');
    });
  });
}
