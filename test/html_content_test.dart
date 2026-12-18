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
    expect(find.byType(Table), findsOneWidget);
    expect(find.textContaining('观察表格', findRichText: true), findsOneWidget);
    expect(find.textContaining('合并单元格', findRichText: true), findsOneWidget);
  });

  testWidgets('HtmlContent 无表格时正常渲染文本', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: HtmlContent('<p>第一行</p><p>第二行</p>')),
    ));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('第一行', findRichText: true), findsOneWidget);
  });
}
