import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'cookie_jar.dart';

/// 统一 HTTP 响应。
class ChaoxingResponse {
  ChaoxingResponse({
    required this.statusCode,
    required this.uri,
    required this.headers,
    required this.bytes,
  });

  final int statusCode;
  final Uri uri;
  final Map<String, List<String>> headers;
  final Uint8List bytes;

  String get text {
    // 超星页面基本是 UTF-8；失败时宽松解码。
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  dynamic get json => jsonDecode(text);

  String? header(String name) {
    for (final e in headers.entries) {
      if (e.key.toLowerCase() == name.toLowerCase() && e.value.isNotEmpty) {
        return e.value.first;
      }
    }
    return null;
  }

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

/// 封装超星请求：手动跟随重定向、逐跳吸收 Set-Cookie、按移动/桌面切换请求头。
class ChaoxingHttp {
  ChaoxingHttp({CookieJar? jar, Dio? dio})
      : jar = jar ?? CookieJar(),
        _dio = dio ?? Dio();

  final CookieJar jar;
  final Dio _dio;

  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 12; MI10) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/108.0.0.0 Mobile Safari/537.36 com.chaoxing.mobile/ChaoXingStudy_3_6.7.2_android_phone_10831_263';

  static const String desktopUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/120.0.0.0 Safari/537.36';

  Future<ChaoxingResponse> request(
    String url, {
    String method = 'GET',
    Map<String, dynamic>? form,
    Map<String, String>? headers,
    bool mobile = false,
    String? referer,
    int maxRedirects = 8,
    bool followRedirects = true,
  }) async {
    var uri = Uri.parse(url);
    var currentMethod = method.toUpperCase();
    Map<String, dynamic>? currentForm = form;

    for (var hop = 0; hop <= maxRedirects; hop++) {
      final reqHeaders = <String, dynamic>{
        'User-Agent': mobile ? mobileUserAgent : desktopUserAgent,
        if (mobile) 'X-Requested-With': 'com.chaoxing.mobile',
        if (mobile) 'Accept-Language': 'zh_CN',
        if (referer != null) 'Referer': referer,
        ...?headers,
      };
      final cookieHeader = jar.headerFor(uri);
      if (cookieHeader.isNotEmpty) reqHeaders['Cookie'] = cookieHeader;

      final Response<List<int>> resp;
      try {
        resp = await _dio.requestUri<List<int>>(
          uri,
          data: currentForm,
          options: Options(
            method: currentMethod,
            headers: reqHeaders,
            followRedirects: false,
            validateStatus: (_) => true,
            responseType: ResponseType.bytes,
            contentType: currentForm != null ? Headers.formUrlEncodedContentType : null,
          ),
        );
      } on DioException catch (e) {
        final err = e.error;
        throw HttpRequestException('请求网络失败：${err ?? e.message}', uri: uri);
      }

      final responseHeaders = _normalizeHeaders(resp.headers.map);
      jar.setFromHeaders(responseHeaders, uri);
      final status = resp.statusCode ?? 0;
      final location = _findHeader(responseHeaders, 'location');

      if (followRedirects && _isRedirect(status) && location != null && location.isNotEmpty) {
        final next = uri.resolve(location);
        if (status == 303 || ((status == 301 || status == 302) && currentMethod != 'GET')) {
          currentMethod = 'GET';
          currentForm = null;
        }
        uri = next;
        continue;
      }

      final raw = resp.data ?? const <int>[];
      return ChaoxingResponse(
        statusCode: status,
        uri: uri,
        headers: responseHeaders,
        bytes: Uint8List.fromList(raw),
      );
    }
    throw HttpRequestException('重定向次数过多', uri: uri);
  }

  Future<ChaoxingResponse> get(
    String url, {
    Map<String, String>? query,
    bool mobile = false,
    String? referer,
  }) {
    var uri = Uri.parse(url);
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: {...uri.queryParameters, ...query});
    }
    return request(uri.toString(), mobile: mobile, referer: referer);
  }

  Future<ChaoxingResponse> postForm(
    String url, {
    Map<String, dynamic>? form,
    bool mobile = false,
    String? referer,
    Map<String, String>? headers,
  }) {
    return request(
      url,
      method: 'POST',
      form: form ?? const {},
      mobile: mobile,
      referer: referer,
      headers: headers,
    );
  }

  /// 上传本地文件（multipart/form-data，字段名默认 upfile）。
  Future<ChaoxingResponse> uploadFile(
    String url, {
    required String filePath,
    required String fieldName,
    String? fileName,
    String? referer,
    void Function(int sent, int total)? onProgress,
  }) async {
    final uri = Uri.parse(url);
    final headers = <String, dynamic>{
      'User-Agent': desktopUserAgent,
      if (referer != null) 'Referer': referer,
      'X-Requested-With': 'XMLHttpRequest',
    };
    final cookieHeader = jar.headerFor(uri);
    if (cookieHeader.isNotEmpty) headers['Cookie'] = cookieHeader;

    final name = fileName ?? filePath.split(RegExp(r'[\\/]')).last;
    final form = FormData.fromMap({
      fieldName: MultipartFile.fromFileSync(filePath, filename: name),
    });

    final Response<List<int>> resp;
    try {
      resp = await _dio.postUri<List<int>>(
        uri,
        data: form,
        options: Options(
          headers: headers,
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
          followRedirects: false,
        ),
        onSendProgress: onProgress,
      );
    } on DioException catch (e) {
      throw HttpRequestException('上传网络失败：${e.error ?? e.message}', uri: uri);
    }

    final responseHeaders = _normalizeHeaders(resp.headers.map);
    jar.setFromHeaders(responseHeaders, uri);
    return ChaoxingResponse(
      statusCode: resp.statusCode ?? 0,
      uri: uri,
      headers: responseHeaders,
      bytes: Uint8List.fromList(resp.data ?? const <int>[]),
    );
  }

  static bool _isRedirect(int status) =>
      status == 301 || status == 302 || status == 303 || status == 307 || status == 308;

  static Map<String, List<String>> _normalizeHeaders(Map<String, List<String>> raw) {
    final result = <String, List<String>>{};
    raw.forEach((k, v) => result[k.toLowerCase()] = v);
    return result;
  }

  static String? _findHeader(Map<String, List<String>> headers, String name) {
    final v = headers[name.toLowerCase()];
    if (v == null || v.isEmpty) return null;
    return v.first;
  }
}

class HttpRequestException implements Exception {
  HttpRequestException(this.message, {this.uri});
  final String message;
  final Uri? uri;

  @override
  String toString() => message;
}
