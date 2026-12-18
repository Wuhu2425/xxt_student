import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/chaoxing_http.dart';
import '../models/attachment.dart';

class DownloadedFile {
  const DownloadedFile({required this.file, required this.fileName});
  final File file;
  final String fileName;
}

/// 文件下载服务：带会话 Cookie 请求、跟随 302 到 CDN、处理 Referer 与文件名。
class DownloadService {
  DownloadService(this.http, {Future<Directory> Function()? baseDirProvider})
      : _baseDirProvider = baseDirProvider;
  // ignore: prefer_initializing_formals

  final ChaoxingHttp http;
  final Future<Directory> Function()? _baseDirProvider;
  final Dio _dio = Dio();

  Future<DownloadedFile> download(
    Attachment attachment, {
    void Function(int received, int? total)? onProgress,
  }) async {
    var uri = Uri.parse(attachment.url);
    Map<String, List<String>> responseHeaders = {};
    Response<ResponseBody>? finalResp;

    for (var hop = 0; hop <= 8; hop++) {
      final headers = <String, dynamic>{
        'User-Agent': ChaoxingHttp.desktopUserAgent,
        'Referer': _refererFor(uri),
      };
      final cookie = http.jar.headerFor(uri);
      if (cookie.isNotEmpty) headers['Cookie'] = cookie;

      final Response<ResponseBody> resp;
      try {
        resp = await _dio.requestUri<ResponseBody>(
          uri,
          options: Options(
            method: 'GET',
            headers: headers,
            followRedirects: false,
            validateStatus: (_) => true,
            responseType: ResponseType.stream,
          ),
        );
      } on DioException catch (e) {
        throw DownloadException('下载失败：${e.error ?? e.message}');
      }

      final h = _normalizeHeaders(resp.headers.map);
      http.jar.setFromHeaders(h, uri);
      final status = resp.statusCode ?? 0;
      final location = _firstHeader(h, 'location');

      if (status >= 300 && status < 400 && location != null && location.isNotEmpty) {
        final next = uri.resolve(location);
        final lowerNext = next.toString().toLowerCase();
        await resp.data?.stream.drain<void>().catchError((_) {});
        if (lowerNext.contains('antispider') || lowerNext.contains('processverify')) {
          throw DownloadException('触发人机验证，请稍后重试');
        }
        uri = next;
        continue;
      }

      if (status != 200) {
        final preview = await _readBodyText(resp.data, maxBytes: 4096);
        if (preview.contains('antispider') || preview.contains('安全验证')) {
          throw DownloadException('触发人机验证，请稍后重试');
        }
        throw DownloadException('下载失败（HTTP $status）');
      }

      final contentType = (_firstHeader(h, 'content-type') ?? '').toLowerCase();
      if (contentType.contains('text/html') && hop < 8) {
        // 部分附件接口（ueditorupload/read 等）返回预览 HTML，真实文件在其中的下载链接里
        final htmlText = await _readBodyText(resp.data, maxBytes: 512 * 1024);
        final downloadUrl = extractViewerDownloadUrl(htmlText, uri);
        if (downloadUrl != null) {
          uri = Uri.parse(downloadUrl);
          continue;
        }
        if (htmlText.contains('antispider') ||
            htmlText.contains('processVerify') ||
            htmlText.contains('安全验证') ||
            htmlText.contains('人机验证')) {
          throw DownloadException('触发人机验证，请稍后重试');
        }
        throw DownloadException('该文件无法直接下载（可能是预览页或需要网页打开）');
      }

      responseHeaders = h;
      finalResp = resp;
      break;
    }

    if (finalResp == null) {
      throw DownloadException('下载重定向次数过多');
    }

    final cd = _firstHeader(responseHeaders, 'content-disposition');
    final serverName = parseContentDispositionFilename(cd);
    final fileName = _sanitizeFileName(serverName ?? attachment.name);
    final dir = await _downloadDir();
    await dir.create(recursive: true);
    final file = await _uniqueFile(dir, fileName);

    final total = int.tryParse(_firstHeader(responseHeaders, 'content-length') ?? '');
    var received = 0;
    final sink = file.openWrite();
    try {
      await for (final chunk in finalResp.data!.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
      throw DownloadException('保存文件失败：$e');
    }

    return DownloadedFile(file: file, fileName: p.basename(file.path));
  }

  Future<Directory> _downloadDir() async {
    final provider = _baseDirProvider;
    final base = provider != null
        ? await provider()
        : await getApplicationDocumentsDirectory();
    return Directory(p.join(base.path, 'downloads'));
  }

  String _refererFor(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host.endsWith('chaoxing.com') || host.endsWith('mooc')) {
      return 'https://mooc1.chaoxing.com/';
    }
    // CDN 直链需要这个 Referer，否则 403
    return 'https://pan-yz.chaoxing.com/';
  }

  static Future<String> _readBodyText(ResponseBody? body, {required int maxBytes}) async {
    if (body == null) return '';
    final chunks = <int>[];
    try {
      await for (final chunk in body.stream) {
        chunks.addAll(chunk);
        if (chunks.length >= maxBytes) break;
      }
    } catch (_) {}
    return utf8.decode(chunks, allowMalformed: true);
  }

  static Future<File> _uniqueFile(Directory dir, String fileName) async {
    final base = p.basenameWithoutExtension(fileName);
    final ext = p.extension(fileName);
    var candidate = File(p.join(dir.path, fileName));
    var i = 1;
    while (await candidate.exists()) {
      candidate = File(p.join(dir.path, '$base($i)$ext'));
      i++;
    }
    return candidate;
  }

  static Map<String, List<String>> _normalizeHeaders(Map<String, List<String>> raw) {
    final result = <String, List<String>>{};
    raw.forEach((k, v) => result[k.toLowerCase()] = v);
    return result;
  }

  static String? _firstHeader(Map<String, List<String>> headers, String name) {
    final v = headers[name.toLowerCase()];
    if (v == null || v.isEmpty) return null;
    return v.first;
  }

  static String _sanitizeFileName(String raw) {
    var name = raw.replaceAll(RegExp(r'[\x00-\x1F\\/:*?"<>|]'), '_').trim();
    name = name.replaceAll(RegExp(r'[. ]+$'), '');
    if (name.isEmpty) return '文件';
    if (name.length > 180) {
      final dot = name.lastIndexOf('.');
      final ext = dot > 0 && name.length - dot <= 10 ? name.substring(dot) : '';
      name = name.substring(0, 180 - ext.length) + ext;
    }
    return name;
  }
}

/// 从预览页 HTML 中提取真实下载链接（如 `a.btnDown` 指向的 CDN 签名地址）。
String? extractViewerDownloadUrl(String html, Uri baseUri) {
  final patterns = [
    RegExp(r'''class\s*=\s*["'][^"']*btnDown[^"']*["'][^>]*href\s*=\s*["']([^"']+)["']''', caseSensitive: false),
    RegExp(r'''href\s*=\s*["']([^"']+)["'][^>]*class\s*=\s*["'][^"']*btnDown[^"']*["']''', caseSensitive: false),
    RegExp(r'''href\s*=\s*["']([^"']*(?:cldisk\.com/download/|/download/)[^"']*)["']''', caseSensitive: false),
  ];
  for (final re in patterns) {
    final m = re.firstMatch(html);
    if (m == null) continue;
    final raw = m.group(1)!.trim();
    if (raw.isEmpty || raw.startsWith('javascript:') || raw.startsWith('#')) continue;
    try {
      return baseUri.resolve(raw).toString();
    } catch (_) {}
  }
  return null;
}

/// 解析 Content-Disposition 中的文件名（兼容 `filename*` 裸 UTF-8 字节）。
String? parseContentDispositionFilename(String? header) {
  if (header == null || header.isEmpty) return null;

  final star = RegExp(r"filename\*\s*=\s*(?:UTF-8|utf-8)''([^;]+)", caseSensitive: false)
      .firstMatch(header);
  if (star != null) {
    final raw = star.group(1)!.trim().replaceAll('"', '');
    final decoded = _decodeFilename(raw);
    if (decoded != null && decoded.isNotEmpty) return decoded;
  }

  final plain = RegExp(r'filename\s*=\s*"?([^";]+)"?', caseSensitive: false).firstMatch(header);
  if (plain != null) {
    final raw = plain.group(1)!.trim();
    final decoded = _decodeFilename(raw);
    if (decoded != null && decoded.isNotEmpty) return decoded;
  }
  return null;
}

String? _decodeFilename(String raw) {
  if (raw.isEmpty) return null;
  // 含 %xx 的 URL 编码形式
  if (raw.contains('%')) {
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {}
  }
  // 裸 UTF-8 字节被按 latin1 解出的情况
  try {
    final bytes = latin1.encode(raw);
    final tryUtf8 = utf8.decode(bytes);
    if (tryUtf8.isNotEmpty) return tryUtf8;
  } catch (_) {}
  return raw;
}

class DownloadException implements Exception {
  DownloadException(this.message);
  final String message;

  @override
  String toString() => message;
}
