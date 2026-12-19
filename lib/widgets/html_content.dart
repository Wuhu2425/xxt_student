import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:provider/provider.dart';

import '../state/session_controller.dart';

/// 渲染题干/选项的富文本 HTML：文字、换行、图片、表格（超星图片需要 Referer）。
class HtmlContent extends StatelessWidget {
  const HtmlContent(this.html, {super.key, this.style, this.textAlign = TextAlign.start});

  final String html;
  final TextStyle? style;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    final fragment = html_parser.parseFragment(html);
    return LayoutBuilder(builder: (context, constraints) {
      final maxWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
      final blocks = _buildBlocks(fragment.nodes, baseStyle, maxWidth, context);
      if (blocks.isEmpty) return const SizedBox.shrink();
      if (blocks.length == 1) return blocks.first;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: blocks);
    });
  }

  List<Widget> _buildBlocks(
    Iterable<dom.Node> nodes,
    TextStyle style,
    double maxWidth,
    BuildContext context, {
    String prefix = '',
  }) {
    final blocks = <Widget>[];
    final spans = <InlineSpan>[];

    void flush() {
      _trimEdges(spans);
      if (spans.isNotEmpty) {
        blocks.add(Text.rich(
          TextSpan(style: style, children: List<InlineSpan>.of(spans)),
          textAlign: textAlign,
        ));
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
          _addImage(node, spans, maxWidth, context);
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
            blocks.addAll(_buildBlocks(li.nodes, _styleForTag(tag, st), maxWidth, context, prefix: bullet));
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

  static void _addImage(dom.Element node, List<InlineSpan> spans, double maxWidth, BuildContext context) {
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
        child: GestureDetector(
          onTap: () => showImagePreviewDialog(context, url),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: _RemoteImage(url: url, maxWidth: maxWidth),
          ),
        ),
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

/// 表格中的单元格布局信息。
class _TableCellSpec {
  const _TableCellSpec({
    required this.element,
    required this.row,
    required this.col,
    required this.rowSpan,
    required this.colSpan,
    required this.textAlign,
  });

  final dom.Element element;
  final int row;
  final int col;
  final int rowSpan;
  final int colSpan;
  final TextAlign textAlign;
}

/// 表格渲染：支持 rowspan / colspan、按单元格 width 属性分配列宽、居中排版。
class _HtmlTable extends StatelessWidget {
  const _HtmlTable({required this.table, required this.style});

  final dom.Element table;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final trs = table.querySelectorAll('tr').where((tr) => _ownerTable(tr) == table).toList();
    if (trs.isEmpty) {
      return HtmlContent(table.innerHtml, style: style);
    }

    final specs = <_TableCellSpec>[];
    final occupied = <String>{};
    var maxCols = 0;
    for (var r = 0; r < trs.length; r++) {
      var c = 0;
      final cells = trs[r].nodes.whereType<dom.Element>().where((e) {
        final t = (e.localName ?? '').toLowerCase();
        return t == 'td' || t == 'th';
      });
      for (final cell in cells) {
        while (occupied.contains('$r,$c')) {
          c++;
        }
        final csRaw = int.tryParse((cell.attributes['colspan'] ?? '').trim()) ?? 1;
        final rsRaw = int.tryParse((cell.attributes['rowspan'] ?? '').trim()) ?? 1;
        final cs = csRaw.clamp(1, 50);
        final rs = rsRaw.clamp(1, trs.length - r);
        for (var rr = r; rr < r + rs; rr++) {
          for (var cc = c; cc < c + cs; cc++) {
            occupied.add('$rr,$cc');
          }
        }
        specs.add(_TableCellSpec(
          element: cell,
          row: r,
          col: c,
          rowSpan: rs,
          colSpan: cs,
          textAlign: _detectAlign(cell),
        ));
        c += cs;
        if (c > maxCols) maxCols = c;
      }
    }
    if (specs.isEmpty) {
      return HtmlContent(table.innerHtml, style: style);
    }
    if (maxCols < 1) maxCols = 1;

    // 根据单元格 width 属性（或文字长度估算）计算各列相对宽度
    final weights = List<double>.filled(maxCols, 0);
    for (final spec in specs) {
      final w = _estimateCellWidth(spec.element);
      final per = w / spec.colSpan;
      for (var c = spec.col; c < spec.col + spec.colSpan && c < maxCols; c++) {
        if (per > weights[c]) weights[c] = per;
      }
    }
    for (var c = 0; c < maxCols; c++) {
      if (weights[c] < 24) weights[c] = 24;
    }

    return LayoutBuilder(builder: (context, constraints) {
      final available =
          constraints.maxWidth.isFinite ? constraints.maxWidth : weights.fold<double>(0, (a, b) => a + b);
      final totalWeight = weights.fold<double>(0, (a, b) => a + b);
      final scale = totalWeight > 0 ? available / totalWeight : 1.0;
      final colWidths = weights.map((w) => w * scale).toList();

      final cellStyle = style.copyWith(
        fontSize: (style.fontSize ?? 14) * 0.9,
        height: 1.35,
      );
      final children = <Widget>[];
      for (final spec in specs) {
        final rawHtml = spec.element.innerHtml.trim();
        children.add(_TableCellSlot(
          col: spec.col,
          colSpan: spec.colSpan,
          row: spec.row,
          rowSpan: spec.rowSpan,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 28),
              child: Align(
                alignment: _alignmentFor(spec.textAlign),
                child: HtmlContent(
                  rawHtml.isEmpty ? ' ' : rawHtml,
                  style: cellStyle,
                  textAlign: spec.textAlign,
                ),
              ),
            ),
          ),
        ));
      }

      return _HtmlTableGrid(
        columnWidths: colWidths,
        borderColor: Theme.of(context).colorScheme.outlineVariant,
        children: children,
      );
    });
  }

  static Alignment _alignmentFor(TextAlign align) {
    switch (align) {
      case TextAlign.center:
        return Alignment.center;
      case TextAlign.right:
      case TextAlign.end:
        return Alignment.centerRight;
      default:
        return Alignment.centerLeft;
    }
  }

  static TextAlign _detectAlign(dom.Element cell) {
    final attr = (cell.attributes['align'] ?? '').trim().toLowerCase();
    if (attr == 'center') return TextAlign.center;
    if (attr == 'right') return TextAlign.right;
    final combined = '${cell.attributes['style'] ?? ''} ${cell.innerHtml}'.toLowerCase();
    if (combined.contains('text-align: center') || combined.contains('text-align:center')) {
      return TextAlign.center;
    }
    if (combined.contains('text-align: right') || combined.contains('text-align:right')) {
      return TextAlign.right;
    }
    return TextAlign.start;
  }

  static double _estimateCellWidth(dom.Element cell) {
    final raw = cell.attributes['width'];
    if (raw != null && raw.trim().isNotEmpty) {
      final v = double.tryParse(raw.replaceAll(RegExp(r'[^0-9.]'), ''));
      if (v != null && v > 0) return v;
    }
    final text = cell.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    var w = 18.0;
    for (final rune in text.runes) {
      w += rune > 255 ? 14.0 : 6.5;
    }
    if (w < 32) w = 32;
    if (w > 220) w = 220;
    return w;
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

// ---------------------------------------------------------------------------
// 自定义表格布局 RenderObject：支持 rowspan/colspan 合并单元格
// ---------------------------------------------------------------------------

class _TableLayoutParentData extends ContainerBoxParentData<RenderBox> {
  int col = 0;
  int colSpan = 1;
  int row = 0;
  int rowSpan = 1;
  double naturalHeight = 0;
}

class _TableCellSlot extends ParentDataWidget<_TableLayoutParentData> {
  const _TableCellSlot({
    required this.col,
    required this.colSpan,
    required this.row,
    required this.rowSpan,
    required super.child,
  });

  final int col;
  final int colSpan;
  final int row;
  final int rowSpan;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as _TableLayoutParentData;
    var needsLayout = false;
    if (data.col != col) {
      data.col = col;
      needsLayout = true;
    }
    if (data.colSpan != colSpan) {
      data.colSpan = colSpan;
      needsLayout = true;
    }
    if (data.row != row) {
      data.row = row;
      needsLayout = true;
    }
    if (data.rowSpan != rowSpan) {
      data.rowSpan = rowSpan;
      needsLayout = true;
    }
    if (needsLayout) {
      final parent = renderObject.parent;
      if (parent is RenderObject) parent.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => _HtmlTableGrid;
}

class _HtmlTableGrid extends MultiChildRenderObjectWidget {
  const _HtmlTableGrid({
    required this.columnWidths,
    required this.borderColor,
    required super.children,
  });

  final List<double> columnWidths;
  final Color borderColor;

  @override
  _RenderHtmlTableGrid createRenderObject(BuildContext context) {
    return _RenderHtmlTableGrid(columnWidths: columnWidths, borderColor: borderColor);
  }

  @override
  void updateRenderObject(BuildContext context, _RenderHtmlTableGrid renderObject) {
    renderObject
      ..columnWidths = columnWidths
      ..borderColor = borderColor;
  }
}

class _RenderHtmlTableGrid extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TableLayoutParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TableLayoutParentData> {
  _RenderHtmlTableGrid({required List<double> columnWidths, required Color borderColor})
      : _columnWidths = columnWidths,
        _borderColor = borderColor;

  List<double> _columnWidths;
  Color _borderColor;

  set columnWidths(List<double> value) {
    if (_sameList(_columnWidths, value)) return;
    _columnWidths = value;
    markNeedsLayout();
  }

  set borderColor(Color value) {
    if (_borderColor == value) return;
    _borderColor = value;
    markNeedsPaint();
  }

  static bool _sameList(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TableLayoutParentData) {
      child.parentData = _TableLayoutParentData();
    }
  }

  @override
  void performLayout() {
    final cols = _columnWidths;
    final totalWidth = cols.fold<double>(0, (a, b) => a + b);

    var maxRow = 0;
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _TableLayoutParentData;
      final end = data.row + data.rowSpan;
      if (end > maxRow) maxRow = end;
      child = data.nextSibling;
    }
    final rowHeights = List<double>.filled(maxRow < 1 ? 1 : maxRow, 0);

    // 第一遍：按列宽约束布局，测量自然高度
    child = firstChild;
    while (child != null) {
      final data = child.parentData! as _TableLayoutParentData;
      final width = _spanCols(cols, data.col, data.colSpan);
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      data.naturalHeight = child.size.height;
      if (data.rowSpan <= 1 && data.row < rowHeights.length) {
        if (data.naturalHeight > rowHeights[data.row]) {
          rowHeights[data.row] = data.naturalHeight;
        }
      }
      child = data.nextSibling;
    }

    // 处理跨行单元格：若跨越多行的高度之和不足，把差值补到最后一行
    for (var pass = 0; pass < 2; pass++) {
      child = firstChild;
      while (child != null) {
        final data = child.parentData! as _TableLayoutParentData;
        if (data.rowSpan > 1) {
          final start = data.row.clamp(0, rowHeights.length - 1);
          final end = (data.row + data.rowSpan).clamp(start + 1, rowHeights.length);
          var sum = 0.0;
          for (var r = start; r < end; r++) {
            sum += rowHeights[r];
          }
          if (data.naturalHeight > sum) {
            rowHeights[end - 1] += data.naturalHeight - sum;
          }
        }
        child = data.nextSibling;
      }
    }

    // 第二遍：给每个单元格确定最终尺寸与位置
    child = firstChild;
    while (child != null) {
      final data = child.parentData! as _TableLayoutParentData;
      final width = _spanCols(cols, data.col, data.colSpan);
      final height = _spanRows(rowHeights, data.row, data.rowSpan);
      final safeHeight = height < 1 ? 1.0 : height;
      child.layout(BoxConstraints.tightFor(width: width, height: safeHeight), parentUsesSize: true);
      data.offset = Offset(
        _prefixSum(cols, data.col),
        _prefixSum(rowHeights, data.row),
      );
      child = data.nextSibling;
    }

    final totalHeight = rowHeights.fold<double>(0, (a, b) => a + b);
    size = constraints.constrain(Size(totalWidth, totalHeight));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
    final paint = Paint()
      ..color = _borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _TableLayoutParentData;
      final rect = Rect.fromLTWH(
        offset.dx + data.offset.dx,
        offset.dy + data.offset.dy,
        child.size.width,
        child.size.height,
      );
      context.canvas.drawRect(rect, paint);
      child = data.nextSibling;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }

  static double _spanCols(List<double> cols, int start, int span) {
    var sum = 0.0;
    for (var i = start; i < start + span && i < cols.length; i++) {
      sum += cols[i];
    }
    return sum;
  }

  static double _spanRows(List<double> rows, int start, int span) {
    var sum = 0.0;
    for (var i = start; i < start + span && i < rows.length; i++) {
      sum += rows[i];
    }
    return sum;
  }

  static double _prefixSum(List<double> values, int count) {
    var sum = 0.0;
    for (var i = 0; i < count && i < values.length; i++) {
      sum += values[i];
    }
    return sum;
  }
}

/// 给超星图片 URL 附带必要的请求头（Referer + 会话 Cookie）。
Map<String, String> _imageHeaders(BuildContext context, String url) {
  var cookie = '';
  try {
    cookie = context.read<SessionController>().http.jar.headerFor(Uri.parse(url));
  } catch (_) {}
  return <String, String>{
    // 超星图片 CDN 需要该 Referer，否则 403
    'Referer': 'https://mooc1.chaoxing.com/',
    if (cookie.isNotEmpty) 'Cookie': cookie,
  };
}

/// 超星图片组件（自动附带 Referer / Cookie）。
class ChaoxingImage extends StatelessWidget {
  const ChaoxingImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final headers = _imageHeaders(context, url);
    final image = Image.network(
      url,
      headers: headers,
      width: width,
      height: height,
      fit: fit,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return SizedBox(
          width: width ?? 56,
          height: height ?? 56,
          child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      },
      errorBuilder: (context, error, stack) => Container(
        width: width,
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: borderRadius ?? BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.broken_image_outlined, size: 16),
            const SizedBox(width: 4),
            Text('图片加载失败', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: image);
    }
    return image;
  }
}

/// 点击题目中的图片后全屏放大预览（支持双指/滚轮缩放）。
Future<void> showImagePreviewDialog(BuildContext context, String url) {
  final headers = _imageHeaders(context, url);
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (ctx) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 5,
              child: Center(
                child: Image.network(
                  url,
                  headers: headers,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stack) => const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.broken_image_outlined, color: Colors.white70, size: 48),
                      SizedBox(height: 8),
                      Text('图片加载失败', style: TextStyle(color: Colors.white70)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: '关闭',
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _RemoteImage extends StatelessWidget {
  const _RemoteImage({required this.url, required this.maxWidth});

  final String url;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: ChaoxingImage(
        url: url,
        fit: BoxFit.contain,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}
