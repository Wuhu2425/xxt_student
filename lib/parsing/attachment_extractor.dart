import 'package:html/dom.dart' as dom;

import '../models/attachment.dart';

/// 从 HTML 文档/片段中提取附件链接（老师附件或提交文件）。
///
/// 超星附件形态多样，这里按多种模式识别：
/// 1. `a[href]` 指向 `ueditorupload/read?objectId=..` 或下载/附件接口；
/// 2. 带 `objectid` / `data-objectid` 属性的元素（如 iframe.attach-iframe）；
/// 3. 以上均无时由调用方决定是否展示原始页面。
List<Attachment> extractAttachments(
  dynamic root, {
  required Uri baseUri,
  required AttachmentSource source,
}) {
  final results = <Attachment>[];
  final seenUrls = <String>{};
  final seenObjectIds = <String>{};

  void add(Attachment a) {
    if (a.url.isEmpty) return;
    if (a.objectId != null && a.objectId!.isNotEmpty && !seenObjectIds.add(a.objectId!)) return;
    if (!seenUrls.add(a.url)) return;
    results.add(a);
  }

  final anchors = (root as dynamic).querySelectorAll('a[href]') as List<dom.Element>;
  for (final a in anchors) {
    final href = (a.attributes['href'] ?? '').trim();
    if (href.isEmpty) continue;
    final lower = href.toLowerCase();
    if (lower.startsWith('javascript:') || lower.startsWith('#') || lower.startsWith('mailto:')) continue;

    final isObject = lower.contains('objectid=') || lower.contains('objectid%3d');
    final isAttachmentLike = lower.contains('ueditorupload') ||
        lower.contains('downloaddata') ||
        lower.contains('attach') ||
        lower.contains('/download') ||
        lower.contains('/ananas/');
    if (!isObject && !isAttachmentLike) continue;

    Uri resolved;
    try {
      resolved = baseUri.resolve(href);
    } catch (_) {
      continue;
    }

    final objectId = resolved.queryParameters['objectId'] ?? resolved.queryParameters['objectid'];
    String? name = resolved.queryParameters['fileOriName'] ??
        resolved.queryParameters['fileName'] ??
        resolved.queryParameters['name'] ??
        resolved.queryParameters['filename'];
    name = name?.trim();
    if (name == null || name.isEmpty) {
      final text = a.text.trim();
      if (text.isNotEmpty && text.length <= 120 && !text.contains('\n')) name = text;
    }
    if (name == null || name.isEmpty) {
      name = _basename(resolved.path);
    }
    if (name.isEmpty) name = '附件';

    add(Attachment(
      name: name,
      url: resolved.toString(),
      objectId: objectId,
      sizeText: _nearbySize(a),
      source: source,
    ));
  }

  // 带 objectid 属性的元素
  for (final el in (root as dynamic).querySelectorAll('[objectid], [data-objectid]') as List<dom.Element>) {
    final objectId = (el.attributes['objectid'] ?? el.attributes['data-objectid'] ?? '').trim();
    if (objectId.isEmpty) continue;
    if (seenObjectIds.contains(objectId)) continue;

    String? name = el.attributes['filename'] ??
        el.attributes['fileoriname'] ??
        el.attributes['fileOriName'] ??
        el.attributes['title'] ??
        el.attributes['name'];
    name = name?.trim();
    if (name == null || name.isEmpty) {
      final text = el.text.trim();
      if (text.isNotEmpty && text.length <= 120) name = text;
    }
    if (name == null || name.isEmpty) {
      // 尝试取最近的附件容器里的文本
      final parentText = el.parent?.text.trim() ?? '';
      if (parentText.isNotEmpty && parentText.length <= 120) name = parentText;
    }
    name ??= '附件_$objectId';

    final url = 'https://mooc1.chaoxing.com/mooc-ans/ueditorupload/read'
        '?objectId=$objectId&fileOriName=${Uri.encodeQueryComponent(name)}';

    add(Attachment(
      name: name,
      url: url,
      objectId: objectId,
      source: source,
    ));
  }

  return results;
}

String _basename(String path) {
  if (path.isEmpty) return '';
  final idx = path.lastIndexOf('/');
  final name = idx >= 0 ? path.substring(idx + 1) : path;
  try {
    return Uri.decodeComponent(name);
  } catch (_) {
    return name;
  }
}

String? _nearbySize(dom.Element el) {
  final own = el.text.trim();
  final m = RegExp(r'\(?([\d.]+\s*(?:KB|MB|GB|B))\)?', caseSensitive: false).firstMatch(own);
  if (m != null) return m.group(1)?.trim();
  final parentText = el.parent?.text ?? '';
  final m2 = RegExp(r'\(?([\d.]+\s*(?:KB|MB|GB|B))\)?', caseSensitive: false).firstMatch(parentText);
  return m2?.group(1)?.trim();
}

/// 判断 HTML 是否含人机验证/反爬页面。
bool isAntispiderHtml(String htmlText) {
  return htmlText.contains('antispider') ||
      htmlText.contains('processVerify') ||
      htmlText.contains('安全验证') ||
      htmlText.contains('人机验证');
}
