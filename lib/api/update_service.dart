import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:package_info_plus/package_info_plus.dart';

class UpdateAsset {
  const UpdateAsset({required this.name, required this.downloadUrl, required this.size});
  final String name;
  final String downloadUrl;
  final int size;
}

class UpdateInfo {
  const UpdateInfo({
    required this.tagName,
    required this.version,
    required this.title,
    required this.notes,
    required this.releaseUrl,
    this.assets = const [],
  });

  /// 原始 tag，如 v1.0.1
  final String tagName;

  /// 规范化版本号，如 1.0.1
  final String version;
  final String title;
  final String notes;
  final String releaseUrl;
  final List<UpdateAsset> assets;
}

class UpdateCheckResult {
  const UpdateCheckResult({required this.currentVersion, this.latest});

  final String currentVersion;

  /// 最新版本信息；null 表示当前已是最新版本。
  final UpdateInfo? latest;

  bool get hasUpdate => latest != null;
}

class UpdateService {
  static const String repo = 'Wuhu2425/xxt_student';
  static const String _latestReleaseApi = 'https://api.github.com/repos/$repo/releases/latest';

  /// 检查 GitHub Release 是否有比当前应用更新的版本。
  /// 优先走 GitHub REST API；匿名 API 被限流（HTTP 403）或失败时自动回退到
  /// GitHub Releases 网页解析，避免因共享 IP 限流导致检查更新不可用。
  Future<UpdateCheckResult> checkForUpdate() async {
    final pkg = await PackageInfo.fromPlatform();
    final current = pkg.version;
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      validateStatus: (_) => true,
      headers: {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'xxt_student/${pkg.version}',
      },
    ));

    UpdateInfo? info;
    String? apiError;
    try {
      info = await _fetchViaApi(dio);
    } catch (e) {
      apiError = e is UpdateException ? e.message : '$e';
    }
    if (info == null) {
      try {
        info = await _fetchViaHtml(dio);
      } catch (e) {
        final fallbackError = e is UpdateException ? e.message : '$e';
        throw UpdateException(
          '检查更新失败：${apiError ?? fallbackError}'
          '${apiError != null ? '（页面兜底也失败：$fallbackError）' : ''}',
        );
      }
    }
    final hasNew = compareVersions(info.version, current) > 0;
    return UpdateCheckResult(currentVersion: current, latest: hasNew ? info : null);
  }

  Future<UpdateInfo> _fetchViaApi(Dio dio) async {
    final Response<dynamic> resp;
    try {
      resp = await dio.getUri<dynamic>(Uri.parse(_latestReleaseApi));
    } on DioException catch (e) {
      throw UpdateException('网络错误（${e.message ?? e.type.name}）');
    }
    if (resp.statusCode == 404) {
      throw UpdateException('仓库暂无 Release');
    }
    if (resp.statusCode != 200) {
      throw UpdateException('HTTP ${resp.statusCode}');
    }
    dynamic json = resp.data;
    if (json is String) {
      try {
        json = jsonDecode(json);
      } catch (_) {
        json = null;
      }
    }
    if (json is! Map) {
      throw UpdateException('返回数据格式异常');
    }
    return parseLatestRelease(Map<String, dynamic>.from(json));
  }

  Future<UpdateInfo> _fetchViaHtml(Dio dio) async {
    const htmlHeaders = {
      'Accept': 'text/html,application/xhtml+xml',
      'User-Agent': 'Mozilla/5.0 (compatible; xxt_student-updater)',
    };
    final Response<dynamic> latestResp;
    try {
      latestResp = await dio.getUri<dynamic>(
        Uri.parse('https://github.com/$repo/releases/latest'),
        options: Options(
          followRedirects: false,
          responseType: ResponseType.plain,
          headers: htmlHeaders,
        ),
      );
    } on DioException catch (e) {
      throw UpdateException('网络错误（${e.message ?? e.type.name}）');
    }
    var tag = parseLatestTagFromLocation(latestResp.headers.value('location'));
    // 万一重定向已被跟随或 location 缺失，则从页面内容里找 release tag 链接
    tag ??= parseLatestTagFromLocation(latestResp.data?.toString());
    if (tag == null || tag.isEmpty) {
      throw UpdateException('无法获取最新 Release 版本（HTTP ${latestResp.statusCode}）');
    }
    final tagName = tag;
    final releaseUrl =
        'https://github.com/$repo/releases/tag/${Uri.encodeComponent(tagName)}';

    final assets = <UpdateAsset>[];
    try {
      final assetsResp = await dio.getUri<dynamic>(
        Uri.parse(
          'https://github.com/$repo/releases/expanded_assets/${Uri.encodeComponent(tagName)}',
        ),
        options: Options(responseType: ResponseType.plain, headers: htmlHeaders),
      );
      if (assetsResp.statusCode == 200) {
        assets.addAll(parseExpandedAssetsHtml(assetsResp.data?.toString() ?? ''));
      }
    } catch (_) {
      // 资源列表获取失败不阻塞版本检查，下载时仍可回退到 Release 页面
    }

    var notes = '';
    try {
      final pageResp = await dio.getUri<dynamic>(
        Uri.parse(releaseUrl),
        options: Options(responseType: ResponseType.plain, headers: htmlHeaders),
      );
      if (pageResp.statusCode == 200) {
        notes = parseReleaseNotesHtml(pageResp.data?.toString() ?? '');
      }
    } catch (_) {}

    return UpdateInfo(
      tagName: tagName,
      version: normalizeVersion(tagName),
      title: tagName,
      notes: notes,
      releaseUrl: releaseUrl,
      assets: assets,
    );
  }

  /// 从 `/releases/latest` 的 Location 头（或包含 tag 链接的 HTML）中解析 tag。
  static String? parseLatestTagFromLocation(String? location) {
    if (location == null || location.isEmpty) return null;
    final m = RegExp(r'/releases/tag/([^/?#"\s<>]+)').firstMatch(location);
    if (m == null) return null;
    final raw = m.group(1)!;
    String tag;
    try {
      tag = Uri.decodeComponent(raw);
    } catch (_) {
      tag = raw;
    }
    tag = tag.trim();
    return tag.isEmpty ? null : tag;
  }

  /// 解析 `/releases/expanded_assets/<tag>` 页面中的安装包链接。
  static List<UpdateAsset> parseExpandedAssetsHtml(String html) {
    final assets = <UpdateAsset>[];
    final seen = <String>{};
    final re = RegExp(r'href="([^"]*/releases/download/[^"]+)"', caseSensitive: false);
    for (final m in re.allMatches(html)) {
      var href = m.group(1)!.replaceAll('&amp;', '&').trim();
      if (href.isEmpty) continue;
      if (href.startsWith('/')) href = 'https://github.com$href';
      if (!href.startsWith('https://') && !href.startsWith('http://')) continue;
      if (!seen.add(href)) continue;
      String name;
      try {
        name = Uri.decodeComponent(Uri.parse(href).pathSegments.last);
      } catch (_) {
        name = Uri.parse(href).pathSegments.last;
      }
      if (name.isEmpty) continue;
      assets.add(UpdateAsset(name: name, downloadUrl: href, size: 0));
    }
    return assets;
  }

  /// 解析 Release tag 页面中的更新说明（`.markdown-body`）为纯文本。
  static String parseReleaseNotesHtml(String html) {
    if (html.trim().isEmpty) return '';
    try {
      final doc = html_parser.parse(html);
      final el = doc.querySelector('.markdown-body') ??
          doc.querySelector('[data-test-selector="body-content"]');
      if (el == null) return '';
      return _htmlToPlainText(el.innerHtml);
    } catch (_) {
      return '';
    }
  }

  static String _htmlToPlainText(String html) {
    final withBreaks = html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(?:p|div|li|h[1-6]|tr)>', caseSensitive: false), '\n');
    String text;
    try {
      final parsed = html_parser.parse(withBreaks);
      text = parsed.body?.text ?? parsed.documentElement?.text ?? '';
    } catch (_) {
      text = withBreaks.replaceAll(RegExp(r'<[^>]+>'), '');
    }
    return text
        .replaceAll('\u00a0', ' ')
        .replaceAll(RegExp(r'[ \t]+\n'), '\n')
        .replaceAll(RegExp(r'\n[ \t]+'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  /// 解析 GitHub Releases API `/releases/latest` 返回的 JSON。
  static UpdateInfo parseLatestRelease(Map<String, dynamic> json) {
    final tag = (json['tag_name'] ?? '').toString().trim();
    final version = normalizeVersion(tag.isNotEmpty ? tag : (json['name'] ?? '').toString());
    final assets = <UpdateAsset>[];
    final rawAssets = json['assets'];
    if (rawAssets is List) {
      for (final a in rawAssets) {
        if (a is Map) {
          final name = (a['name'] ?? '').toString();
          final url = (a['browser_download_url'] ?? '').toString();
          final size = a['size'] is num ? (a['size'] as num).toInt() : 0;
          if (name.isNotEmpty && url.isNotEmpty) {
            assets.add(UpdateAsset(name: name, downloadUrl: url, size: size));
          }
        }
      }
    }
    return UpdateInfo(
      tagName: tag,
      version: version,
      title: (json['name'] ?? tag).toString(),
      notes: (json['body'] ?? '').toString(),
      releaseUrl: (json['html_url'] ?? 'https://github.com/$repo/releases').toString(),
      assets: assets,
    );
  }

  /// 当前运行平台标识：android / ios / macos / windows / linux。
  static String currentPlatformKey() {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    return 'unknown';
  }

  /// 根据当前系统从 Release 资源中挑选对应的安装包。
  /// 例如 Android -> *-android.apk，macOS -> *-macos.dmg，Windows -> *-windows-setup.exe。
  static UpdateAsset? pickAssetForPlatform(UpdateInfo info, {String? platform}) {
    final p = (platform ?? currentPlatformKey()).toLowerCase();
    List<String>? keywords;
    switch (p) {
      case 'android':
        keywords = const ['android', '.apk'];
        break;
      case 'windows':
        keywords = const ['windows', '.exe'];
        break;
      case 'macos':
        keywords = const ['macos', '.dmg'];
        break;
      case 'linux':
        keywords = const ['linux'];
        break;
      default:
        return null;
    }
    for (final asset in info.assets) {
      final name = asset.name.toLowerCase();
      var matched = true;
      for (final kw in keywords) {
        if (!name.contains(kw)) {
          matched = false;
          break;
        }
      }
      if (matched) return asset;
    }
    return null;
  }

  /// 点击「下载」时真正打开的地址：有对应平台安装包直接用下载直链，否则回退到 Release 页面。
  static String resolveDownloadUrl(UpdateInfo info, {String? platform}) {
    final asset = pickAssetForPlatform(info, platform: platform);
    return asset?.downloadUrl ?? info.releaseUrl;
  }

  /// 去掉前缀 v 与预发布/构建后缀，如 "v1.0.0-beta+1" -> "1.0.0"。
  static String normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) v = v.substring(1);
    final cut = v.indexOf(RegExp(r'[-+\s]'));
    if (cut > 0) v = v.substring(0, cut);
    return v;
  }

  /// 比较两个版本号：<0 表示 a 较旧，0 相同，>0 表示 a 较新。
  static int compareVersions(String a, String b) {
    List<int> parts(String s) => normalizeVersion(s)
        .split('.')
        .map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final pa = parts(a);
    final pb = parts(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }
}

class UpdateException implements Exception {
  UpdateException(this.message);
  final String message;

  @override
  String toString() => message;
}
