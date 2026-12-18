import 'dart:io' show HttpDate;

/// 多域 Cookie 管理（参考 alanmacX/Chaoxing-Assignment-API 的 cookie-jar.js）。
///
/// 支持 host-only 与 Domain 属性两种 cookie；按域名/路径/secure 匹配发送。
class CookieEntry {
  CookieEntry({
    required this.name,
    required this.value,
    required this.domain,
    required this.hostOnly,
    required this.path,
    this.expires,
    this.secure = false,
    this.httpOnly = false,
  });

  final String name;
  final String value;

  /// 不带前导点的域名（小写）。
  final String domain;

  /// 无 Domain 属性时为 true，仅对响应主机精确生效。
  final bool hostOnly;
  final String path;
  final DateTime? expires;
  final bool secure;
  final bool httpOnly;

  bool get isExpired => expires != null && expires!.isBefore(DateTime.now());

  Map<String, dynamic> toJson() => {
        'name': name,
        'value': value,
        'domain': domain,
        'hostOnly': hostOnly,
        'path': path,
        'expires': expires?.toIso8601String(),
        'secure': secure,
        'httpOnly': httpOnly,
      };

  factory CookieEntry.fromJson(Map<String, dynamic> json) => CookieEntry(
        name: json['name'] as String? ?? '',
        value: json['value'] as String? ?? '',
        domain: (json['domain'] as String? ?? '').toLowerCase(),
        hostOnly: json['hostOnly'] as bool? ?? true,
        path: json['path'] as String? ?? '/',
        expires: json['expires'] == null ? null : DateTime.tryParse(json['expires'] as String),
        secure: json['secure'] as bool? ?? false,
        httpOnly: json['httpOnly'] as bool? ?? false,
      );
}

class CookieJar {
  CookieJar([Iterable<CookieEntry> initial = const []]) {
    for (final c in initial) {
      _put(c);
    }
  }

  final Map<String, CookieEntry> _cookies = {};

  String _identity(String name, String domain, String path) => '$name|$domain|$path';

  void _put(CookieEntry entry) {
    if (entry.name.isEmpty) return;
    _cookies[_identity(entry.name, entry.domain, entry.path)] = entry;
  }

  /// 吸收响应头里的所有 Set-Cookie。
  ///
  /// [headers] 的 key 可能大小写混用，值为该头部的多个值。
  void setFromHeaders(Map<String, List<String>> headers, Uri requestUri) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() != 'set-cookie') continue;
      for (final raw in entry.value) {
        setCookieHeader(raw, requestUri);
      }
    }
  }

  void setCookieHeader(String raw, Uri requestUri) {
    final parts = raw.split(';');
    if (parts.isEmpty) return;
    final first = parts.first;
    final eq = first.indexOf('=');
    if (eq <= 0) return;
    final name = first.substring(0, eq).trim();
    final value = first.substring(eq + 1).trim();
    if (name.isEmpty) return;

    String? domainAttr;
    String? pathAttr;
    DateTime? expires;
    var secure = false;
    var httpOnly = false;

    for (var i = 1; i < parts.length; i++) {
      final attr = parts[i].trim();
      if (attr.isEmpty) continue;
      final aEq = attr.indexOf('=');
      final key = (aEq < 0 ? attr : attr.substring(0, aEq)).trim().toLowerCase();
      final val = aEq < 0 ? '' : attr.substring(aEq + 1).trim();
      switch (key) {
        case 'domain':
          if (val.isNotEmpty) domainAttr = val.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
          break;
        case 'path':
          if (val.isNotEmpty) pathAttr = val;
          break;
        case 'expires':
          expires = _parseCookieDate(val);
          break;
        case 'max-age':
          final secs = int.tryParse(val);
          if (secs != null) expires = DateTime.now().add(Duration(seconds: secs));
          break;
        case 'secure':
          secure = true;
          break;
        case 'httponly':
          httpOnly = true;
          break;
      }
    }

    final hostOnly = domainAttr == null;
    final domain = domainAttr ?? requestUri.host.toLowerCase();
    final path = pathAttr ?? _defaultPath(requestUri.path);

    if (expires != null && !expires.isAfter(DateTime.now())) {
      _cookies.remove(_identity(name, domain, path));
      return;
    }

    _put(CookieEntry(
      name: name,
      value: value,
      domain: domain,
      hostOnly: hostOnly,
      path: path,
      expires: expires,
      secure: secure,
      httpOnly: httpOnly,
    ));
  }

  static DateTime? _parseCookieDate(String val) {
    try {
      // HTTP 日期格式（RFC 1123 等）
      return HttpDate.parse(val);
    } catch (_) {
      try {
        return DateTime.parse(val);
      } catch (_) {
        return null;
      }
    }
  }

  static String _defaultPath(String requestPath) {
    if (requestPath.isEmpty || !requestPath.startsWith('/')) return '/';
    final idx = requestPath.lastIndexOf('/');
    if (idx <= 0) return '/';
    return requestPath.substring(0, idx);
  }

  void removeExpired() {
    _cookies.removeWhere((_, c) => c.isExpired);
  }

  /// 用另一个 jar 的内容整体替换当前内容（用于从本地会话恢复）。
  void copyFrom(CookieJar other) {
    _cookies.clear();
    for (final c in other.cookies) {
      _put(c);
    }
  }

  bool _domainMatches(CookieEntry c, String host) {
    if (c.hostOnly) return host == c.domain;
    return host == c.domain || host.endsWith('.${c.domain}');
  }

  bool _pathMatches(CookieEntry c, String path) {
    if (c.path == '/' || c.path.isEmpty) return true;
    if (path == c.path) return true;
    final prefix = c.path.endsWith('/') ? c.path : '${c.path}/';
    return path.startsWith(prefix);
  }

  /// 生成请求用的 Cookie 头；无匹配返回空串。
  String headerFor(Uri uri) {
    removeExpired();
    final host = uri.host.toLowerCase();
    final path = uri.path.isEmpty ? '/' : uri.path;
    final matching = _cookies.values.where((c) {
      if (c.secure && uri.scheme != 'https') return false;
      if (!_domainMatches(c, host)) return false;
      if (!_pathMatches(c, path)) return false;
      return true;
    }).toList()
      ..sort((a, b) => b.path.length.compareTo(a.path.length));
    if (matching.isEmpty) return '';
    return matching.map((c) => '${c.name}=${c.value}').join('; ');
  }

  List<CookieEntry> get cookies => _cookies.values.toList();

  void clear([bool Function(CookieEntry c)? predicate]) {
    if (predicate == null) {
      _cookies.clear();
    } else {
      _cookies.removeWhere((_, c) => predicate(c));
    }
  }

  List<Map<String, dynamic>> toJson() => _cookies.values.map((c) => c.toJson()).toList();

  static CookieJar fromJson(dynamic data) {
    final jar = CookieJar();
    if (data is List) {
      for (final item in data) {
        if (item is Map) {
          jar._put(CookieEntry.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return jar;
  }
}
