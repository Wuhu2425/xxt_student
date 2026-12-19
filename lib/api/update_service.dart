import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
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

    final Response<dynamic> resp;
    try {
      resp = await dio.getUri<dynamic>(Uri.parse(_latestReleaseApi));
    } on DioException catch (e) {
      throw UpdateException('检查更新失败：网络错误（${e.message ?? e.type.name}）');
    }
    if (resp.statusCode == 404) {
      throw UpdateException('检查更新失败：仓库暂无 Release');
    }
    if (resp.statusCode != 200) {
      throw UpdateException('检查更新失败：HTTP ${resp.statusCode}');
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
      throw UpdateException('检查更新失败：返回数据格式异常');
    }
    final info = parseLatestRelease(Map<String, dynamic>.from(json));
    final hasNew = compareVersions(info.version, current) > 0;
    return UpdateCheckResult(currentVersion: current, latest: hasNew ? info : null);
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
