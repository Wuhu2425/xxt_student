import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xxt_student/widgets/html_content.dart';

void main() {
  testWidgets('HtmlContent 渲染段落、表格与单元格内容', (tester) async {
    const html = '''
      <p>题目：观察表格</p>
      <table>
        <thead><tr><th>名称</th><th>版本</th><th>说明</th></tr></thead>
        <tbody>
          <tr><td>Pandas</td><td>1.15</td><td>数据分析库，提供 DataFrame 等数据结构</td></tr>
          <tr><td colspan="2">合并单元格</td><td>其它</td></tr>
        </tbody>
      </table>
      <p>结束</p>''';
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: HtmlContent(html),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('观察表格', findRichText: true), findsOneWidget);
    expect(find.textContaining('合并单元格', findRichText: true), findsOneWidget);
    expect(find.textContaining('数据分析库', findRichText: true), findsOneWidget);
  });

  testWidgets('HtmlContent 表格支持 rowspan / colspan 合并单元格', (tester) async {
    const html = '''
      <p>每次访问地址、对应的 Cache 数据和命中与缺失情况如下所示：</p>
      <table>
        <tr><td colspan="3"><p style="text-align: center">块号(i)</p></td><td><p style="text-align: center">0</p></td><td><p style="text-align: center">1</p></td></tr>
        <tr><td colspan="3"><p style="text-align: center">访问地址</p></td><td></td><td></td></tr>
        <tr><td rowspan="4"><p style="text-align: center">行索引</p></td><td rowspan="2"><p style="text-align: center">0</p></td><td><p style="text-align: center">0</p></td><td></td><td></td></tr>
        <tr><td><p style="text-align: center">1</p></td><td></td><td></td></tr>
        <tr><td rowspan="2"><p style="text-align: center">1</p></td><td><p style="text-align: center">0</p></td><td></td><td></td></tr>
        <tr><td><p style="text-align: center">1</p></td><td></td><td></td></tr>
      </table>''';
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox(width: 520, child: HtmlContent(html)),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('块号(i)', findRichText: true), findsOneWidget);
    expect(find.textContaining('行索引', findRichText: true), findsOneWidget);
    // 所有单元格都在，没有因合并丢失内容
    expect(find.textContaining('访问地址', findRichText: true), findsWidgets);
  });

  testWidgets('HtmlContent 无表格时正常渲染文本', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: HtmlContent('<p>第一行</p><p>第二行</p>')),
    ));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('第一行', findRichText: true), findsOneWidget);
  });
}
