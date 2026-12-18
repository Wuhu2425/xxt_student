import 'package:flutter_test/flutter_test.dart';
import 'package:xxt_student/core/cookie_jar.dart';

void main() {
  group('CookieJar', () {
    test('Domain 属性 cookie 跨子域发送，host-only 仅匹配主机', () {
      final jar = CookieJar();
      jar.setFromHeaders({
        'Set-Cookie': [
          'UID=abc; Domain=chaoxing.com; Path=/',
          'HOSTONLY=xyz; Path=/',
        ],
      }, Uri.parse('https://passport2.chaoxing.com/login'));

      expect(jar.headerFor(Uri.parse('https://mooc1.chaoxing.com/mooc2/work/list')), contains('UID=abc'));
      expect(jar.headerFor(Uri.parse('https://mooc1.chaoxing.com/mooc2/work/list')), isNot(contains('HOSTONLY')));
      expect(jar.headerFor(Uri.parse('https://passport2.chaoxing.com/refreshQRCode')), contains('HOSTONLY=xyz'));
    });

    test('Path 匹配与排序', () {
      final jar = CookieJar();
      jar.setFromHeaders({
        'Set-Cookie': [
          'A=1; Path=/',
          'B=2; Path=/mooc2',
        ],
      }, Uri.parse('https://mooc1.chaoxing.com/'));
      expect(jar.headerFor(Uri.parse('https://mooc1.chaoxing.com/mooc2/work')), 'B=2; A=1');
      expect(jar.headerFor(Uri.parse('https://mooc1.chaoxing.com/mooc')), 'A=1');
    });

    test('secure 仅 https 发送', () {
      final jar = CookieJar();
      jar.setFromHeaders({
        'Set-Cookie': ['S=1; Path=/; Secure'],
      }, Uri.parse('https://i.chaoxing.com/'));
      expect(jar.headerFor(Uri.parse('http://i.chaoxing.com/')), isEmpty);
      expect(jar.headerFor(Uri.parse('https://i.chaoxing.com/')), 'S=1');
    });

    test('Max-Age=0 删除 cookie，过期的会被清理', () {
      final jar = CookieJar();
      jar.setFromHeaders({
        'Set-Cookie': [
          'TMP=1; Path=/',
          'TMP=; Path=/; Max-Age=0',
          'OLD=1; Path=/; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
        ],
      }, Uri.parse('https://i.chaoxing.com/'));
      expect(jar.cookies, isEmpty);
    });

    test('JSON 序列化与 copyFrom', () {
      final jar = CookieJar();
      jar.setFromHeaders({
        'Set-Cookie': ['UID=abc; Domain=.chaoxing.com; Path=/; Max-Age=3600'],
      }, Uri.parse('https://passport2.chaoxing.com/login'));
      final json = jar.toJson();
      expect(json.single['domain'], 'chaoxing.com');
      expect(json.single['hostOnly'], false);

      final restored = CookieJar.fromJson(json);
      expect(restored.headerFor(Uri.parse('https://mooc1.chaoxing.com/x')), 'UID=abc');

      final other = CookieJar();
      other.copyFrom(restored);
      expect(other.headerFor(Uri.parse('https://mooc1.chaoxing.com/x')), 'UID=abc');
    });

    test('headerFor 大小写无关的响应头名', () {
      final jar = CookieJar();
      jar.setFromHeaders({
        'set-cookie': ['U=1; Path=/'],
      }, Uri.parse('https://i.chaoxing.com/'));
      expect(jar.headerFor(Uri.parse('https://i.chaoxing.com/')), 'U=1');
    });
  });
}
