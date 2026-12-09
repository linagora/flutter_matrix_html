import 'package:flutter/material.dart';
import 'package:flutter_highlight/themes/monokai.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_matrix_html/flutter_html.dart';
import 'package:flutter_test/flutter_test.dart';

const _red = Color(0xFFFF0000);
const _green = Color(0xFF00FF00);
const _blue = Color(0xFF0000FF);

Future<void> _pump(
  WidgetTester tester,
  String html, {
  Color? icBg,
  Color? icText,
  Color? cbBg,
  Color? cbBorder,
  Color? cbText,
  Color? bqBorder,
  Color? bqText,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Html(
          data: html,
          defaultTextStyle: const TextStyle(fontSize: 14, color: Colors.black),
          inlineCodeBackgroundColor: icBg,
          inlineCodeTextColor: icText,
          codeBlockBackgroundColor: cbBg,
          codeBlockBorderColor: cbBorder,
          codeBlockTextColor: cbText,
          blockquoteBorderColor: bqBorder,
          blockquoteTextColor: bqText,
        ),
      ),
    ),
  );
  await tester.pump();
}

Iterable<Border?> _borders(WidgetTester tester) => tester
    .widgetList<Container>(find.byType(Container))
    .map((c) => c.decoration)
    .whereType<BoxDecoration>()
    .map((d) => d.border as Border?);

HighlightView _highlight(WidgetTester tester) =>
    tester.widget<HighlightView>(find.byType(HighlightView));

Color? _colorOf(WidgetTester tester, String text) {
  Color? found;
  tester
      .widget<RichText>(find.text(text, findRichText: true))
      .text
      .visitChildren((s) {
    if (s is TextSpan && s.text == text) found = s.style?.color;
    return true;
  });
  return found;
}

void main() {
  const inline = '<code>abc</code>';
  const block = '<pre><code class="language-dart">var a = 1;</code></pre>';
  const quote = '<blockquote>quoted</blockquote>';

  group('defaults unchanged', () {
    testWidgets('inline code', (tester) async {
      await _pump(tester, inline);
      final box = tester.widget<ColoredBox>(find.byType(ColoredBox).last);
      expect(box.color, monokaiTheme['root']!.backgroundColor);
    });
    testWidgets('code block', (tester) async {
      await _pump(tester, block);
      final root = _highlight(tester).theme['root']!;
      expect(root.backgroundColor, monokaiTheme['root']!.backgroundColor);
      expect(root.color, monokaiTheme['root']!.color);
      expect(_borders(tester).any((b) => b?.top.color == Colors.black), true);
    });
    testWidgets('blockquote', (tester) async {
      await _pump(tester, quote);
      expect(_borders(tester).any((b) => b?.left.color == Colors.black), true);
    });
  });

  group('params applied', () {
    testWidgets('inline code background', (tester) async {
      await _pump(tester, inline, icBg: _red);
      expect(
        tester.widget<ColoredBox>(find.byType(ColoredBox).last).color,
        _red,
      );
    });
    testWidgets('inline code text', (tester) async {
      await _pump(tester, inline, icText: _green);
      expect(_colorOf(tester, 'abc'), _green);
    });
    testWidgets('code block background and text', (tester) async {
      await _pump(tester, block, cbBg: _red, cbText: _green);
      final root = _highlight(tester).theme['root']!;
      expect(root.backgroundColor, _red);
      expect(root.color, _green);
    });
    testWidgets('code block border', (tester) async {
      await _pump(tester, block, cbBorder: _blue);
      expect(_borders(tester).any((b) => b?.top.color == _blue), true);
    });
    testWidgets('blockquote border', (tester) async {
      await _pump(tester, quote, bqBorder: _blue);
      expect(_borders(tester).any((b) => b?.left.color == _blue), true);
    });
    testWidgets('blockquote text', (tester) async {
      await _pump(tester, quote, bqText: _green);
      expect(_colorOf(tester, 'quoted'), _green);
    });
  });
}
