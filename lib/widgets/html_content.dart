import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:provider/provider.dart';

import '../state/session_controller.dart';

/// 渲染题干/选项的富文本 HTML：文字、换行、图片、表格（超星图片需要 Referer）。
class HtmlContent extends StatelessWidget {
  const HtmlContent(this.html, {super.key, this.style});

  final String html;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    final fragment = html_parser.parseFragment(html);
    return LayoutBuilder(builder: (context, constraints) {
      final maxWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
      final blocks = _buildBlocks(fragment.nodes, baseStyle, maxWidth);
      if (blocks.isEmpty) return const SizedBox.shrink();
      if (blocks.length == 1) return blocks.first;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: blocks);
    });
  }

  List<Widget> _buildBlocks(
    Iterable<dom.Node> nodes,
    TextStyle style,
    double maxWidth, {
    String prefix = '',
  }) {
    final blocks = <Widget>[];
    final spans = <InlineSpan>[];

    void flush() {
      _trimEdges(spans);
      if (spans.isNotEmpty) {
        blocks.add(Text.rich(TextSpan(style: style, children: List<InlineSpan>.of(spans))));
        spans.clear();
      }
    }

    void walk(Iterable<dom.Node> ns, TextStyle st, {String pre = ''}) {
      if (pre.isNotEmpty) spans.add(TextSpan(text: pre, style: st));
      for (final node in ns) {
        if (node is dom.Text) {
          final text = node.text.replaceAll(RegExp(r'[\r\n\t]+'), ' ');
          if (text.isNotEmpty) spans.add(TextSpan(text: text, style: st));
          continue;
        }
        if (node is! dom.Element) continue;
        final tag = (node.localName ?? '').toLowerCase();
        if (tag == 'br') {
          spans.add(const TextSpan(text: '\n'));
          continue;
        }
        if (tag == 'img') {
          _addImage(node, spans, maxWidth);
          continue;
        }
        if (tag == 'script' || tag == 'style') continue;
        if (tag == 'table') {
          flush();
          blocks.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: _HtmlTable(table: node, style: st),
          ));
          continue;
        }
        if (tag == 'ul' || tag == 'ol') {
          flush();
          var idx = 1;
          for (final li in node.nodes.whereType<dom.Element>()) {
            if ((li.localName ?? '').toLowerCase() != 'li') continue;
            final bullet = tag == 'ol' ? '${idx++}. ' : '• ';
            blocks.addAll(_buildBlocks(li.nodes, _styleForTag(tag, st), maxWidth, prefix: bullet));
          }
          continue;
        }
        if (_blockTags.contains(tag)) {
          _addNewline(spans);
          walk(node.nodes, _styleForTag(tag, st));
          _addNewline(spans);
          continue;
        }
        // 行内元素（span / a / font / b / i / sup / sub ...）
        walk(node.nodes, _styleForTag(tag, st));
      }
    }

    walk(nodes, style, pre: prefix);
    flush();
    return blocks;
  }

  static const Set<String> _blockTags = {
    'p', 'div', 'li', 'tr', 'td', 'th', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
    'blockquote', 'pre', 'section', 'article', 'center',
  };

  static void _addImage(dom.Element node, List<InlineSpan> spans, double maxWidth) {
    final src = (node.attributes['src'] ??
            node.attributes['data-src'] ??
            node.attributes['data-original'] ??
            '')
        .trim();
    if (src.isEmpty) return;
    final url = _resolveImageUrl(src);
    spans.add(WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: _RemoteImage(url: url, maxWidth: maxWidth),
      ),
    ));
  }

  static void _addNewline(List<InlineSpan> spans) {
    if (spans.isEmpty) return;
    final last = spans.last;
    if (last is TextSpan && (last.text ?? '').endsWith('\n')) return;
    spans.add(const TextSpan(text: '\n'));
  }

  static void _trimEdges(List<InlineSpan> spans) {
    while (spans.isNotEmpty) {
      final first = spans.first;
      if (first is TextSpan) {
        final t = (first.text ?? '').replaceFirst(RegExp(r'^\n+'), '');
        if (t.isEmpty) {
          spans.removeAt(0);
        } else {
          spans[0] = TextSpan(text: t, style: first.style);
          break;
        }
      } else {
        break;
      }
    }
    while (spans.isNotEmpty) {
      final last = spans.last;
      if (last is TextSpan) {
        final t = (last.text ?? '').replaceFirst(RegExp(r'\n+$'), '');
        if (t.isEmpty) {
          spans.removeAt(spans.length - 1);
        } else {
          spans[spans.length - 1] = TextSpan(text: t, style: last.style);
          break;
        }
      } else {
        break;
      }
    }
  }

  static TextStyle _styleForTag(String tag, TextStyle base) {
    switch (tag) {
      case 'b':
      case 'strong':
        return base.copyWith(fontWeight: FontWeight.bold);
      case 'i':
      case 'em':
        return base.copyWith(fontStyle: FontStyle.italic);
      case 'u':
        return base.copyWith(decoration: TextDecoration.underline);
      case 's':
      case 'del':
        return base.copyWith(decoration: TextDecoration.lineThrough);
      case 'sub':
      case 'sup':
        return base.copyWith(fontSize: (base.fontSize ?? 14) * 0.75);
      default:
        if (tag.startsWith('h') && tag.length == 2) {
          return base.copyWith(fontWeight: FontWeight.bold);
        }
        return base;
    }
  }

  static String _resolveImageUrl(String src) {
    if (src.startsWith('//')) return 'https:$src';
    if (src.startsWith('http://') || src.startsWith('https://')) return src;
    if (src.startsWith('/')) return 'https://mooc1.chaoxing.com$src';
    return src;
  }
}

/// 表格渲染：按行/单元格解析为 Flutter Table；支持单元格内文字、图片与嵌套 HTML。
class _HtmlTable extends StatelessWidget {
  const _HtmlTable({required this.table, required this.style});

  final dom.Element table;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final rows = table.querySelectorAll('tr').where((tr) => _ownerTable(tr) == table).toList();
    if (rows.isEmpty) {
      return HtmlContent(table.innerHtml, style: style);
    }

    final grid = <List<dom.Element?>>[];
    var maxCols = 1;
    for (final tr in rows) {
      final cells = tr.nodes.whereType<dom.Element>().where((e) {
        final t = (e.localName ?? '').toLowerCase();
        return t == 'td' || t == 'th';
      }).toList();
      if (cells.isEmpty) continue;
      final expanded = <dom.Element?>[];
      for (final c in cells) {
        final colspan = int.tryParse((c.attributes['colspan'] ?? '').trim()) ?? 1;
        expanded.add(c);
        for (var i = 1; i < colspan.clamp(1, 8); i++) {
          expanded.add(null);
        }
      }
      if (expanded.length > maxCols) maxCols = expanded.length;
      grid.add(expanded);
    }
    if (grid.isEmpty) {
      return HtmlContent(table.innerHtml, style: style);
    }

    final borderColor = Theme.of(context).colorScheme.outlineVariant;
    return Table(
      defaultColumnWidth: const FlexColumnWidth(),
      border: TableBorder.all(color: borderColor, width: 0.8),
      children: grid.map((row) {
        final cells = List<dom.Element?>.of(row);
        while (cells.length < maxCols) {
          cells.add(null);
        }
        return TableRow(
          children: cells.map((cell) {
            if (cell == null) return const SizedBox.shrink();
            final isHeader = (cell.localName ?? '').toLowerCase() == 'th';
            final cellStyle = style.copyWith(
              fontWeight: isHeader ? FontWeight.bold : style.fontWeight,
              fontSize: (style.fontSize ?? 14) * 0.92,
              height: 1.35,
            );
            final cellHtml = cell.innerHtml.trim();
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: HtmlContent(cellHtml.isEmpty ? ' ' : cellHtml, style: cellStyle),
            );
          }).toList(),
        );
      }).toList(),
    );
  }

  /// 找到 tr 所属的直接 table（排除单元格内嵌套表格的 tr）。
  static dom.Element? _ownerTable(dom.Element node) {
    var p = node.parent;
    while (p != null) {
      if ((p.localName ?? '').toLowerCase() == 'table') return p;
      p = p.parent;
    }
    return null;
  }
}

class _RemoteImage extends StatelessWidget {
  const _RemoteImage({required this.url, required this.maxWidth});

  final String url;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    var cookie = '';
    try {
      cookie = context.read<SessionController>().http.jar.headerFor(Uri.parse(url));
    } catch (_) {}
    final headers = <String, String>{
      // 超星图片 CDN 需要该 Referer，否则 403
      'Referer': 'https://mooc1.chaoxing.com/',
      if (cookie.isNotEmpty) 'Cookie': cookie,
    };
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.network(
          url,
          headers: headers,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return const SizedBox(
              width: 56,
              height: 56,
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            );
          },
          errorBuilder: (context, error, stack) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.broken_image_outlined, size: 16),
                const SizedBox(width: 4),
                Text('图片加载失败', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
