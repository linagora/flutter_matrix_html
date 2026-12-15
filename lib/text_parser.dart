import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as parser;
import 'package:csslib/parser.dart' as cssParser;
import 'package:csslib/visitor.dart' as css;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_highlight/themes/monokai.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:linkfy_text/linkfy_text.dart';

import 'color_extension.dart';
import 'code_block.dart';
import 'image_properties.dart';
import 'spoiler.dart';
import 'pill.dart';
import 'details.dart';
import 'textspan_extension.dart';
import 'node_extension.dart';

typedef CustomRender = Widget Function(dom.Node node, List<Widget> children);
typedef OnTapDownLink = void Function(TapDownDetails tapDownDetails, Link link);
typedef OnTapLink = void Function(Link link);
typedef OnImageTap = void Function(String source);
typedef OnPillTap = void Function(String identifier);
typedef GetMxcUrl = String Function(String mxc, double? width, double? height,
    {bool? animated});
typedef GetPillInfo = Future<Map<String, dynamic>> Function(String identifier);
typedef PillBuilder = Widget? Function(String identifier, String url, OnPillTap? onTap, GetMxcUrl? getMxcUrl);

/// Builder for rendering HTML `<a href>` links as custom [InlineSpan]s.
///
/// Receives the target [url], the already-rendered [childrenSpan] (the inner
/// content of the anchor, possibly rich text), and the ambient [style].
/// Return `null` to fall back to the default [LinkTextSpan] behaviour.
typedef HtmlLinkBuilder = InlineSpan? Function(
  String url,
  InlineSpan childrenSpan,
  TextStyle? style,
);

const OFFSET_TAGS_FONT_SIZE_FACTOR =
    0.7; //The ratio of the parent font for each of the offset tags: sup or sub

const MATRIX_TO_SCHEME = "https://matrix.to/#/";
const MATRIX_SCHEME = "matrix:";

/*
const SUPPORTED_INLINE_ELEMENTS = <String>{
  'b',
  'strong',
  'i',
  'em',
  'br',
  'tt',
  'code',
  'ins',
  'u',
  'sub',
  'sup',
  'del',
  's',
  'strike',
  'span',
  'font',
  'a',
  'img',
};
*/

const _headingTags = <String>{'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};

const SUPPORTED_BLOCK_ELEMENTS = <String>{
  'table',
  'thead',
  'tbody',
  'tfoot',
  'th',
  'td',
  'caption',
  'ul',
  'ol',
  'li',
  'div',
  'p',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'pre',
  'mx-reply',
  'blockquote',
  'hr',
  'details',
  'summary',
};

// ── Emoji-aware span splitting ────────────────────────────────────────────────
// Splits plain-text TextSpan leaves into separate runs for emoji vs regular
// text so that Flutter shapes each emoji run with the platform emoji font
// rather than inheriting Inter (which has placeholder glyphs that block emoji
// fallback). Same fix as Godot PR godotengine/godot#110194.

final _emojiPattern = RegExp( // ignore: deprecated_member_use
  r'('
  r'(?:[\u{1F1E6}-\u{1F1FF}]{2})'        // regional indicator pairs (flags)
  r'|'
  r'(?:[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]'  // base emoji
  r'\u{FE0F}?'                            // optional variation selector-16
  r'(?:[\u{1F3FB}-\u{1F3FF}])?'          // optional skin-tone modifier
  r'(?:\u{200D}[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]'  // ZWJ sequence
  r'\u{FE0F}?'
  r'(?:[\u{1F3FB}-\u{1F3FF}])?)*'
  r')'
  r')',
  unicode: true,
);

String? _platformEmojiFontFamily() {
  if (kIsWeb) return null;
  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      return 'Apple Color Emoji';
    case TargetPlatform.android:
    case TargetPlatform.linux:
      return 'Noto Color Emoji';
    case TargetPlatform.windows:
      return 'Segoe UI Emoji';
    default:
      return null;
  }
}

TextStyle _emojiStyleFrom(TextStyle base) => TextStyle(
      inherit: false,
      fontFamily: _platformEmojiFontFamily(),
      fontFamilyFallback: const [
        'Apple Color Emoji',
        'Noto Color Emoji',
        'Segoe UI Emoji',
        'Noto Emoji',
      ],
      fontSize: base.fontSize ?? 14.0,
      height: base.height,
      color: base.color,
      backgroundColor: base.backgroundColor,
      decoration: base.decoration,
      decorationColor: base.decorationColor,
      decorationStyle: base.decorationStyle,
      decorationThickness: base.decorationThickness,
    );

/// Recursively replaces plain-text [TextSpan] leaves with emoji-aware sub-spans.
/// Spans with a recognizer (links) and [WidgetSpan]s pass through unchanged.
InlineSpan _applyEmojiSplitting(InlineSpan span) {
  if (span is WidgetSpan) return span;
  if (span is! TextSpan) return span;
  if (span.recognizer != null) return span; // link — preserve tap handler

  final originalChildren = span.children;
  if (originalChildren != null && originalChildren.isNotEmpty) {
    return TextSpan(
      text: span.text,
      style: span.style,
      recognizer: span.recognizer,
      children: originalChildren.map(_applyEmojiSplitting).toList(),
    );
  }

  final text = span.text;
  if (text == null || text.isEmpty) return span;

  final style = span.style ?? const TextStyle();
  final emojiStyle = _emojiStyleFrom(style);
  final spans = <InlineSpan>[];
  var lastIndex = 0;

  for (final match in _emojiPattern.allMatches(text)) {
    if (match.start > lastIndex) {
      spans.add(TextSpan(
        text: text.substring(lastIndex, match.start),
        style: style,
      ));
    }
    spans.add(TextSpan(text: match.group(0), style: emojiStyle));
    lastIndex = match.end;
  }

  if (lastIndex < text.length) {
    spans.add(TextSpan(text: text.substring(lastIndex), style: style));
  }

  if (spans.isEmpty) return span; // no emoji found — unchanged
  return TextSpan(children: spans);
}
// ─────────────────────────────────────────────────────────────────────────────

class TextParser extends StatelessWidget {
  TextParser({
    this.shrinkToFit = false,
    this.onTapLink,
    this.renderNewlines = false,
    required this.html,
    this.onImageError,
    this.linkStyle = const TextStyle(
      decoration: TextDecoration.underline,
      color: Colors.blueAccent,
      decorationColor: Colors.blueAccent,
    ),
    this.onPillTap,
    this.getPillInfo,
    this.imageProperties,
    this.onImageTap,
    this.showImages = true,
    this.getMxcUrl,
    this.maxLines,
    this.defaultTextStyle,
    this.emoteSize,
    this.setCodeLanguage,
    this.getCodeLanguage,
    this.inlineSpanEnd,
    this.pillBuilder,
    this.linkTypes,
    this.onTapDownLink,
    this.linkBuilder,
    this.inlineCodeBackgroundColor,
    this.inlineCodeTextColor,
    this.codeBlockBackgroundColor,
    this.codeBlockBorderColor,
    this.codeBlockTextColor,
    this.codeBlockTheme,
    this.blockquoteBorderColor,
    this.blockquoteTextColor,
  });

  final double indentSize = 10.0;

  final bool shrinkToFit;
  final OnTapDownLink? onTapDownLink;
  final HtmlLinkBuilder? linkBuilder;
  final OnTapLink? onTapLink;
  final bool renderNewlines;
  final String html;
  final ImageErrorListener? onImageError;
  final TextStyle? linkStyle;
  final OnPillTap? onPillTap;
  final GetPillInfo? getPillInfo;
  final ImageProperties? imageProperties;
  final OnImageTap? onImageTap;
  final bool showImages;
  final GetMxcUrl? getMxcUrl;
  final int? maxLines;
  final TextStyle? defaultTextStyle;
  final double? emoteSize;
  final SetCodeLanguage? setCodeLanguage;
  final GetCodeLanguage? getCodeLanguage;
  final InlineSpan? inlineSpanEnd;
  final PillBuilder? pillBuilder;
  final List<LinkType>? linkTypes;
  final Color? inlineCodeBackgroundColor;
  final Color? inlineCodeTextColor;
  final Color? codeBlockBackgroundColor;
  final Color? codeBlockBorderColor;
  final Color? codeBlockTextColor;
  final Map<String, TextStyle>? codeBlockTheme;
  final Color? blockquoteBorderColor;
  final Color? blockquoteTextColor;

  InlineSpan _parseTextNode(
      BuildContext context, ParseContext parseContext, dom.Text node) {
    var finalText = node.text;
    if (parseContext.condenseWhitespace) {
      finalText = _condenseHtmlWhitespace(node.text);
      // condense the whitespace around the tag properly
      if (node.isFirstInBlock) {
        finalText = finalText.trimLeft();
      } else {
        final previousText = node.previousText;
        if (previousText.endsWith(' ') ||
            previousText.endsWith('\n') ||
            previousText.endsWith('\t')) {
          finalText = finalText.trimLeft();
        }
      }
    }
    final builder = linkBuilder;
    if (builder != null && parseContext.insideAnchor) {
      return _applyEmojiSplitting(
        TextSpan(text: finalText, style: parseContext.textStyle),
      );
    }
    final result = LinkifyTextSpans(
      text: finalText,
      onTapDownLink: onTapDownLink,
      onTapLink: onTapLink,
      textStyle: parseContext.textStyle,
      themeData: Theme.of(context),
      linkTypes: linkTypes ?? const [LinkType.phone, LinkType.url],
      linkStyle: parseContext.textStyle.merge(parseContext.linkStyle),
    );
    final emojiResult = _applyEmojiSplitting(result);
    if (builder == null) return emojiResult;
    return _applyLinkBuilderToAutoLinks(emojiResult, builder);
  }

  InlineSpan _applyLinkBuilderToAutoLinks(InlineSpan span, HtmlLinkBuilder builder) {
    if (span is LinkTextSpan && span.link.type == LinkType.url) {
      final url = span.link.value;
      if (url == null || url.isEmpty) return span;
      final built = builder(
        url,
        TextSpan(text: span.text, style: span.style),
        span.style,
      );
      return built ?? span;
    }
    if (span is TextSpan && span.children != null && span.children!.isNotEmpty) {
      return TextSpan(
        text: span.text,
        style: span.style,
        recognizer: span.recognizer,
        children: span.children!.map((c) => _applyLinkBuilderToAutoLinks(c, builder)).toList(),
      );
    }
    return span;
  }

  InlineSpan _optimizeTextspan(InlineSpan textSpan) {
    if (!(textSpan is TextSpan)) {
      return textSpan;
    }
    // if we have only one child and inherit all styles...return it
    if ((textSpan.text?.isEmpty ?? true) &&
        textSpan.children?.length == 1 &&
        (textSpan.style == null || textSpan.style == TextStyle()) &&
        (textSpan.recognizer == null ||
            (textSpan.children!.first is TextSpan &&
                (textSpan.children!.first as TextSpan).recognizer ==
                    textSpan.recognizer))) {
      return _optimizeTextspan(textSpan.children!.first);
    }

    final textSpanChildren = List<InlineSpan>.from(textSpan.children ?? []);

    // if our child node is just blank, then append its child nodes one up
    // so, we flatten the tree
    {
      if (textSpanChildren.isNotEmpty) {
        final optimizedChildren = <InlineSpan>[];
        for (var child in textSpanChildren) {
          child = _optimizeTextspan(child);
          if (child is TextSpan &&
              !(child is LinkTextSpan) &&
              (child.text?.isEmpty ?? true) &&
              (child.style == null || child.style == TextStyle())) {
            if (child.children != null) {
              optimizedChildren.addAll(child.children!);
            }
          } else {
            optimizedChildren.add(child);
          }
        }
        textSpanChildren.clear();
        textSpanChildren.addAll(optimizedChildren);
      }
    }
    // now we try to merge children together
    {
      if (textSpanChildren.isNotEmpty) {
        final optimizedChildren = <InlineSpan>[];
        for (final child in textSpanChildren) {
          final lastChild =
              optimizedChildren.isEmpty ? null : optimizedChildren.last;
          if (lastChild != null &&
              lastChild is TextSpan &&
              child is TextSpan &&
              (lastChild.children?.isEmpty ?? true) &&
              (child.children?.isEmpty ?? true) &&
              (lastChild.style ?? TextStyle()) ==
                  (child.style ?? TextStyle()) &&
              lastChild.recognizer == child.recognizer) {
            optimizedChildren.removeLast();
            // since we checked that the two recognizers are the same, we don't need to
            // dispose them here yet.
            optimizedChildren.add(TextSpan(
              text: (lastChild.text ?? '') + (child.text ?? ''),
              style: child.style,
              recognizer: child.recognizer,
            ));
          } else {
            optimizedChildren.add(child);
          }
        }
        textSpanChildren.clear();
        textSpanChildren.addAll(optimizedChildren);
      }
    }
    // we don't care much about additional optimization for now
    return TextSpan(
      text: textSpan.text,
      children: textSpanChildren,
      style: textSpan.style,
      recognizer: textSpan.recognizer,
      mouseCursor: textSpan.mouseCursor,
      onEnter: textSpan.onEnter,
      onExit: textSpan.onExit,
      semanticsLabel: textSpan.semanticsLabel,
      locale: textSpan.locale,
      spellOut: textSpan.spellOut,
    );
  }

  InlineSpan _parseInlineChildNodes(
    BuildContext context,
    ParseContext parseContext,
    List<dom.Node> nodes, {
    dom.Node? parent,
  }) {
    final children = <InlineSpan>[];
    for (final node in nodes) {
      final ts = _parseInlineNode(context, parseContext, node);
      children.add(ts);
    }
    if (parent is dom.Element && parent.localName?.toLowerCase() == 'code') {
      return WidgetSpan(
        child: ColoredBox(
          color: inlineCodeBackgroundColor ??
              monokaiTheme['root']?.backgroundColor ??
              Colors.transparent,
          child: Text.rich(TextSpan(children: children)),
        ),
      );
    }
    return TextSpan(children: children);
  }

  List<_ParseRubyResult> _parseChildRuby(
      BuildContext context, ParseContext parseContext, List<dom.Node> nodes) {
    final res = <_ParseRubyResult>[];
    var children = <InlineSpan>[];
    for (final node in nodes) {
      final tag = node is dom.Element ? node.localName?.toLowerCase() : null;
      if (tag == 'rp') {
        continue; // ignore rp tags
      } else if (tag == 'rt') {
        // do ruby magic
        final nextContext = ParseContext.fromContext(parseContext);
        final fontSize = nextContext.textStyle.fontSize ?? 14.0;
        nextContext.textStyle = nextContext.textStyle.merge(
          TextStyle(
            fontSize: fontSize * OFFSET_TAGS_FONT_SIZE_FACTOR,
          ),
        );
        final ts = _parseInlineNode(context, nextContext, node);
        res.add(_ParseRubyResult(
          text: ts,
          base: TextSpan(children: children),
        ));
        children = <InlineSpan>[];
      } else {
        final ts = _parseInlineNode(context, parseContext, node);
        children.add(ts);
      }
    }
    if (children.isNotEmpty) {
      res.add(_ParseRubyResult(
        text: TextSpan(),
        base: TextSpan(children: children),
      ));
    }
    return res;
  }

  InlineSpan _parseInlineNode(
      BuildContext context, ParseContext parseContext, dom.Node node) {
    if (node is dom.Text) {
      return _parseTextNode(context, parseContext, node);
    } else if (node is dom.Element) {
      final tag = node.localName?.toLowerCase();
      if (SUPPORTED_BLOCK_ELEMENTS.contains(tag)) {
        return TextSpan(
          children: <InlineSpan>[
            TextSpan(text: '\n'),
            WidgetSpan(child: _parseNode(context, parseContext, node)),
            TextSpan(text: '\n'),
          ],
        );
      }
      final nextContext = ParseContext.fromContext(parseContext);
      final fontSize = nextContext.textStyle.fontSize ?? 14.0;
      switch (tag) {
        case 'b':
        case 'strong':
          nextContext.textStyle = nextContext.textStyle
              .merge(TextStyle(fontWeight: FontWeight.bold));
          break;
        case 'i':
        case 'em':
          nextContext.textStyle = nextContext.textStyle
              .merge(TextStyle(fontStyle: FontStyle.italic));
          break;
        case 'br':
          return TextSpan(text: '\n', style: parseContext.textStyle);
        case 'tt':
          nextContext.textStyle =
              nextContext.textStyle.merge(TextStyle(fontFamily: 'monospace'));
          nextContext.linkStyle = parseContext.linkStyle.merge(TextStyle(
            fontFamily: 'monospace',
          ));
          break;
        case 'code':
          nextContext.textStyle = nextContext.textStyle.merge(TextStyle(
            fontFamily: 'monospace',
            color: inlineCodeTextColor ?? monokaiTheme['root']?.color,
          ));
          nextContext.linkStyle = nextContext.linkStyle.merge(TextStyle(
            fontFamily: 'monospace',
            color: inlineCodeTextColor ?? monokaiTheme['root']?.color,
          ));
          break;
        case 'ins':
        case 'u':
          nextContext.textStyle = nextContext.textStyle
              .merge(TextStyle(decoration: TextDecoration.underline));
          break;
        case 'sub':
          // at bottom
          nextContext.textStyle = nextContext.textStyle.merge(
            TextStyle(
              fontSize: fontSize * OFFSET_TAGS_FONT_SIZE_FACTOR,
            ),
          );
          break;
        case 'sup':
          // at top
          nextContext.textStyle = nextContext.textStyle.merge(
            TextStyle(
              fontSize: fontSize * OFFSET_TAGS_FONT_SIZE_FACTOR,
            ),
          );
          return WidgetSpan(
            alignment: PlaceholderAlignment.top,
            child: _parseChildNodes(context, nextContext, node.nodes),
          );
        case 'del':
        case 's':
        case 'strike':
          nextContext.textStyle = nextContext.textStyle
              .merge(TextStyle(decoration: TextDecoration.lineThrough));
          break;
        case 'span':
          if (node.attributes['data-mx-color'] != null) {
            nextContext.textStyle = nextContext.textStyle.merge(TextStyle(
                color: CssColor.fromCss(
              node.attributes['data-mx-color'],
            )));
          }
          if (node.attributes['data-mx-bg-color'] != null) {
            nextContext.textStyle = nextContext.textStyle.merge(TextStyle(
                backgroundColor: CssColor.fromCss(
              node.attributes['data-mx-bg-color'],
            )));
          }
          // we need to hackingly check the outerHtml as the atributes don't contain blank ones, somehow
          if (node.attributes['data-mx-spoiler'] != null ||
              node.outerHtml.split('>').first.contains('data-mx-spoiler')) {
            return WidgetSpan(
              child: Spoiler(
                reason: node.attributes['data-mx-spoiler'],
                child: _parseChildNodes(context, nextContext, node.nodes),
              ),
            );
          }
          // maybe we have latex stuff?
          if (node.attributes['data-mx-maths'] != null) {
            return WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Math.tex(
                  // we just did a null check here...
                  node.attributes['data-mx-maths']!,
                  onErrorFallback: (_) =>
                      Text(node.attributes['data-mx-maths']!),
                  textStyle: parseContext.textStyle,
                  mathStyle: MathStyle.text,
                ),
              ),
            );
          }
          break;
        case 'font':
          if (node.attributes['color'] != null ||
              node.attributes['data-mx-color'] != null) {
            nextContext.textStyle = nextContext.textStyle.merge(TextStyle(
                color: CssColor.fromCss(
              node.attributes['color'] ?? node.attributes['data-mx-color'],
            )));
          }
          if (node.attributes['data-mx-bg-color'] != null) {
            nextContext.textStyle = nextContext.textStyle.merge(TextStyle(
                backgroundColor: CssColor.fromCss(
              node.attributes['data-mx-bg-color'],
            )));
          }
          break;
        case 'a':
          final url = node.attributes['href'];
          final urlLower = url?.toLowerCase();
          if (url != null &&
              urlLower != null &&
              (urlLower.startsWith(MATRIX_SCHEME) ||
                  urlLower.startsWith(MATRIX_TO_SCHEME))) {
            // this might be a pill!
            var isPill = true;
            var identifier = url;
            if (urlLower.startsWith(MATRIX_TO_SCHEME)) {
              final urlPart =
                  url.substring(MATRIX_TO_SCHEME.length).split('?').first;
              try {
                identifier = Uri.decodeComponent(urlPart);
              } catch (_) {
                identifier = urlPart;
              }
              isPill = RegExp(r'^[@#!+][^:]+:[^/]+$') // ignore: deprecated_member_use
                  .firstMatch(identifier) !=
                  null;
            } else {
              final match = RegExp(r'^matrix:(r|roomid|u)/([^/]+)$') // ignore: deprecated_member_use
                  .firstMatch(urlLower.split('?').first.split('#').first);
              isPill = match != null && match.group(2) != null;
              if (isPill) {
                final sigil = {
                  'r': '#',
                  'roomid': '!',
                  'u': '@',
                }[match.group(1)];
                if (sigil == null) {
                  isPill = false;
                } else {
                  identifier = sigil + match.group(2)!;
                }
              }
            }
            if (isPill) {
              return WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child:
                    pillBuilder?.call(identifier, url, onPillTap, getMxcUrl) ??
                        Pill(
                          identifier: identifier,
                          url: url,
                          future: getPillInfo?.call(url),
                          onTap: onPillTap,
                          getMxcUrl: getMxcUrl,
                        ),
              );
            }
          }
          nextContext.textStyle =
              parseContext.textStyle.merge(parseContext.linkStyle);
          if (linkBuilder != null) {
            nextContext.insideAnchor = true;
          }
          final childrenSpan =
              _parseInlineChildNodes(context, nextContext, node.nodes);
          final builtByLinkBuilder =
              linkBuilder?.call(url ?? '', childrenSpan, nextContext.textStyle);
          if (builtByLinkBuilder != null) return builtByLinkBuilder;
          return LinkTextSpan(
            style: nextContext.textStyle,
            link: Link.parse(value: url ?? '', type: LinkType.url),
            onTapLink: onTapLink,
            onTapDownLink: onTapDownLink,
            children: <InlineSpan>[childrenSpan],
          );
        case 'img':
          if (!showImages || node.attributes['src'] == null) {
            return TextSpan();
          }
          var width = imageProperties?.width ??
              ((node.attributes['width'] != null)
                  ? double.tryParse(node.attributes['width']!)
                  : null);
          var height = imageProperties?.height ??
              ((node.attributes['height'] != null)
                  ? double.tryParse(node.attributes['height']!)
                  : null);

          if (emoteSize != null &&
              (node.attributes['data-mx-emote'] != null ||
                  node.outerHtml.split('>').first.contains('data-mx-emote') ||
                  node.attributes['data-mx-emoticon'] != null ||
                  node.outerHtml
                      .split('>')
                      .first
                      .contains('data-mx-emoticon'))) {
            // we have an emote and a set emote size....use that instead!
            width = null;
            height = emoteSize;
          }
          final url =
              node.attributes['src']!.startsWith('mxc:') && getMxcUrl != null
                  ? getMxcUrl!(node.attributes['src']!, width, height,
                      animated: true)
                  : '';
          return WidgetSpan(
            alignment: PlaceholderAlignment.bottom,
            child: GestureDetector(
              onTap: () => onImageTap?.call(node.attributes['src']!),
              child: Image(
                image: CachedNetworkImageProvider(
                  url,
                  scale: imageProperties?.scale ?? 1.0,
                ),
                frameBuilder: (context, child, frame, _) {
                  if (node.attributes['alt'] != null && frame == null) {
                    return Text(
                      node.attributes['alt']!,
                      style: parseContext.textStyle,
                      textAlign: TextAlign.center,
                      maxLines: maxLines,
                    );
                  }
                  if (frame != null) {
                    return child;
                  }
                  return Container();
                },
                width: (width ?? -1) > 0 ? width : null,
                height: (height ?? -1) > 0 ? height : null,
                matchTextDirection:
                    imageProperties?.matchTextDirection ?? false,
                centerSlice: imageProperties?.centerSlice,
                filterQuality:
                    imageProperties?.filterQuality ?? FilterQuality.low,
                alignment: imageProperties?.alignment ?? Alignment.center,
                colorBlendMode: imageProperties?.colorBlendMode,
                fit: imageProperties?.fit,
                color: imageProperties?.color,
                repeat: imageProperties?.repeat ?? ImageRepeat.noRepeat,
                semanticLabel: imageProperties?.semanticLabel,
                excludeFromSemantics:
                    (imageProperties?.semanticLabel == null) ? true : false,
              ),
            ),
          );
        case 'ruby':
          final parsedStyle = node.attributes['style'] != null
              ? cssParser.parse('.tag {${node.attributes['style']}}')
              : null;
          final under = (parsedStyle?.topLevels.isNotEmpty ?? false) &&
                  parsedStyle?.topLevels.first is css.RuleSet
              ? (parsedStyle!.topLevels.first as css.RuleSet)
                  .declarationGroup
                  .declarations
                  .any((d) =>
                      (d is css.Declaration) &&
                      d.property == 'ruby-position' &&
                      (d.expression is css.Expressions) &&
                      ((d.expression as css.Expressions)
                          .expressions
                          .isNotEmpty) &&
                      ((d.expression as css.Expressions).expressions.first
                          is css.LiteralTerm) &&
                      ((d.expression as css.Expressions).expressions.first
                                  as css.LiteralTerm)
                              .text
                              .toLowerCase() ==
                          'under')
              : false;
          final res = _parseChildRuby(context, parseContext, node.nodes);
          final children = <InlineSpan>[];
          for (final r in res) {
            children.add(WidgetSpan(
              child: Column(
                children: <Widget>[
                  CleanRichText(r.base, maxLines: maxLines),
                  CleanRichText(r.text, maxLines: maxLines),
                ],
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                verticalDirection:
                    under ? VerticalDirection.down : VerticalDirection.up,
              ),
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
            ));
          }
          return TextSpan(children: children);
      }
      return _parseInlineChildNodes(
        context,
        nextContext,
        node.nodes,
        parent: node,
      );
    } else {
      return WidgetSpan(child: _parseNode(context, parseContext, node));
    }
  }

  List<Widget> _parseChildNodesList(BuildContext context,
      ParseContext parseContext, List<dom.Node> nodes, Iterable<String> tags) {
    final widgets = <Widget>[];
    for (final node in nodes) {
      if (node is! dom.Element ||
          !tags.contains(node.localName?.toLowerCase())) {
        continue;
      }
      widgets.add(_parseNode(context, parseContext, node));
    }
    return widgets;
  }

  _ParseTableResult _parseChildTable(
      BuildContext context, ParseContext parseContext, List<dom.Node> nodes) {
    final rows = <List<Widget>>[];
    Widget? caption;
    for (final node in nodes) {
      if (!(node is dom.Element)) {
        continue;
      }
      final tag = node.localName?.toLowerCase();
      if ({'thead', 'tbody', 'tfoot'}.contains(tag)) {
        rows.addAll(_parseChildTable(context, parseContext, node.nodes).rows);
      } else if (tag == 'tr') {
        rows.add(_parseChildNodesList(
            context, parseContext, node.nodes, {'td', 'th'}));
      } else if (tag == 'caption') {
        final nextContext = ParseContext.fromContext(parseContext);
        nextContext.textStyle = nextContext.textStyle.merge(TextStyle(
          fontSize: (nextContext.textStyle.fontSize ?? 14.0) * (18.0 / 14.0),
          fontWeight: FontWeight.w600,
        ));
        caption = _parseChildNodes(context, nextContext, node.nodes);
      }
    }
    var maxColumns = 0;
    for (final r in rows) {
      if (r.length > maxColumns) {
        maxColumns = r.length;
      }
    }
    for (final r in rows) {
      while (r.length < maxColumns) {
        r.add(Container());
      }
    }
    return _ParseTableResult(
      rows: rows,
      caption: caption,
    );
  }

  Widget _parseChildNodes(
      BuildContext context, ParseContext parseContext, List<dom.Node> nodes,
      {Iterable<String>? ignoreTags}) {
    var currentChildren = <InlineSpan>[];
    final widgets = <Widget>[];
    var lastNodeBlock = false;
    // Tag of the last block element added, so paragraph-to-paragraph
    // transitions can use a full blank-line gap (WYSIWYG) while other
    // block transitions keep the compact 4px spacing.
    String? lastBlockTag;
    final fontSize = parseContext.textStyle.fontSize ?? 14.0;
    final cleanup = (bool thisNodeBlock, bool lastElement, [double spacing = 4]) {
      if (currentChildren.isNotEmpty) {
        widgets.add(CleanRichText(
          _optimizeTextspan(TextSpan(children: currentChildren)),
          maxLines: maxLines,
        ));
        currentChildren = <InlineSpan>[];
      }
      // trailing blank nodes and trailing SizedBox'es
      while (widgets.isNotEmpty &&
          ((widgets.last is SizedBox) ||
              (widgets.last is CleanRichText &&
                  (widgets.last as CleanRichText).child is TextSpan &&
                  ((widgets.last as CleanRichText).child as TextSpan)
                      .isBlank))) {
        widgets.removeLast();
      }
      if ((thisNodeBlock || lastNodeBlock) &&
          !lastElement &&
          widgets.isNotEmpty) {
        widgets.add(SizedBox(height: spacing));
      }
    };
    for (final node in nodes) {
      if (node is dom.Element &&
          (node.localName?.toLowerCase() == 'mx-reply' ||
              (ignoreTags != null &&
                  ignoreTags.contains(node.localName?.toLowerCase())))) {
        continue;
      }
      final widget = _parseNode(context, parseContext, node);
      final thisTag =
          node is dom.Element ? node.localName?.toLowerCase() : null;
      final thisNodeBlock = SUPPORTED_BLOCK_ELEMENTS.contains(thisTag);
      if (widget is CleanRichText && !lastNodeBlock && !thisNodeBlock) {
        currentChildren.add(widget.child);
      } else {
        // A blank line typed by the user becomes two <p> paragraphs; give
        // those a full line-height gap so the blank line stays visible.
        final paragraphGap = thisTag == 'p' && lastBlockTag == 'p';
        final afterHeading = _headingTags.contains(lastBlockTag);
        cleanup(thisNodeBlock, false,
            afterHeading ? 0 : (paragraphGap ? fontSize : 4.0));
        widgets.add(widget);
      }
      if (thisNodeBlock) lastBlockTag = thisTag;
      lastNodeBlock = thisNodeBlock;
    }
    cleanup(lastNodeBlock, true);
    while (maxLines != null && widgets.length > maxLines!) {
      widgets.removeLast();
    }
    if (widgets.length == 1) {
      return widgets.first;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: widgets,
    );
  }

  // TW-1328: replace bullet points with a dash
  // static const _listBulletPoints = <String>['●', '○', '■', '‣'];

  Widget _parseNode(
      BuildContext context, ParseContext parseContext, dom.Node node) {
    if (node is dom.Text) {
      return CleanRichText(_parseTextNode(context, parseContext, node),
          maxLines: maxLines);
    } else if (node is dom.Element) {
      final tag = node.localName?.toLowerCase();
      if (!SUPPORTED_BLOCK_ELEMENTS.contains(tag)) {
        return CleanRichText(_parseInlineNode(context, parseContext, node),
            maxLines: maxLines);
      }
      final nextContext = ParseContext.fromContext(parseContext);
      final fontSize = nextContext.textStyle.fontSize ?? 14.0;
      switch (node.localName?.toLowerCase()) {
        case 'blockquote':
          if (blockquoteTextColor != null) {
            nextContext.textStyle = nextContext.textStyle
                .merge(TextStyle(color: blockquoteTextColor));
          }
          return Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                    color: blockquoteBorderColor ??
                        defaultTextStyle?.color ??
                        Colors.black,
                    width: 3),
              ),
            ),
            padding: EdgeInsets.only(
              left: 6.0,
              right: 2.0,
              top: 2.0,
              bottom: 2.0,
            ),
            child: _parseChildNodes(context, nextContext, node.nodes),
          );
        case 'pre':
          final textNodes = List<dom.Node>.from(node.nodes);
          textNodes.removeWhere((n) => !(n is dom.Text));
          final elementNodes = List<dom.Node>.from(node.nodes);
          elementNodes.removeWhere((n) => !(n is dom.Element));
          if (textNodes.every((n) => n.text?.trim().isEmpty ?? true) &&
              elementNodes.length == 1 &&
              (elementNodes.first as dom.Element).localName == "code") {
            // alright, we have a <pre><code> which means code block
            // soooo....let's syntax-highlight it properly!
            final language = (elementNodes.first as dom.Element)
                .classes
                .cast<String?>()
                .firstWhere((s) => s?.startsWith('language-') ?? false,
                    orElse: () => null)
                ?.substring('language-'.length);
            final rawCode = elementNodes.first.text ?? '';
            final code = HtmlUnescape().convert(rawCode);
            return CodeBlock(
              code,
              language: language,
              setCodeLanguage: setCodeLanguage,
              getCodeLanguage: getCodeLanguage,
              borderColor: codeBlockBorderColor ??
                  defaultTextStyle?.color ??
                  Colors.black,
              backgroundColor: codeBlockBackgroundColor,
              textColor: codeBlockTextColor,
              theme: codeBlockTheme,
              maxLines: maxLines,
            );
          }
          nextContext.condenseWhitespace = false;
          nextContext.textStyle = nextContext.textStyle.merge(TextStyle(
            fontFamily: 'monospace',
          ));
          break;
        case 'div':
          if (node.attributes['data-mx-maths'] != null) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(
                node.attributes['data-mx-maths']!,
                onErrorFallback: (_) => Text(node.attributes['data-mx-maths']!),
                textStyle: parseContext.textStyle,
                mathStyle: MathStyle.display,
              ),
            );
          }
          break;
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
        case 'h5':
        case 'h6':
          // Like the web client: body size, bold, no margin.
          nextContext.textStyle = nextContext.textStyle
              .merge(TextStyle(fontWeight: FontWeight.bold));
          break;
        case 'ul':
          // TW-1328: replace bullet points with a dash
          // final bulletPoint = _listBulletPoints[
          //     parseContext.listDepth % _listBulletPoints.length];
          final bulletPoint = '-';
          final bulletPointToTextSpacing = ' ';
          nextContext.listDepth++;
          final entries =
              _parseChildNodesList(context, nextContext, node.nodes, {'li'});
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: entries.take(maxLines ?? entries.length).map((e) {
              return Padding(
                padding: EdgeInsets.symmetric(vertical: 0.5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(bulletPoint + bulletPointToTextSpacing,
                        style: parseContext.textStyle),
                    Flexible(child: e),
                  ],
                ),
              );
            }).toList(),
          );
        case 'ol':
          nextContext.listDepth++;
          var entry = 1;
          if (node.attributes['start'] is String &&
              RegExp(r'^[0-9]+$', multiLine: false) // ignore: deprecated_member_use
                  .hasMatch(node.attributes['start']!)) {
            entry = int.parse(node.attributes['start']!);
          }
          final entries =
              _parseChildNodesList(context, nextContext, node.nodes, {'li'});
          final olWidth =
              fontSize * ((entry + entries.length).toString().length) * 0.6 + 5;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: entries.map((e) {
              return Padding(
                padding: EdgeInsets.symmetric(vertical: 0.5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    SizedBox(
                      width: olWidth,
                      child: Text('${entry++}.', style: parseContext.textStyle),
                    ),
                    Flexible(child: e),
                  ],
                ),
              );
            }).toList(),
          );
        case 'table':
          final res = _parseChildTable(context, parseContext, node.nodes);
          final table = Table(
            border:
                TableBorder.all(color: defaultTextStyle?.color ?? Colors.black),
            children: res.rows
                .map((r) => TableRow(
                      children: r,
                    ))
                .toList(),
          );
          if (res.caption == null) {
            return table;
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              res.caption!,
              table,
            ],
          );
        case 'td':
          return Padding(
            padding: EdgeInsets.all(2.0),
            child: _parseChildNodes(context, nextContext, node.nodes),
          );
        case 'th':
          nextContext.textStyle = nextContext.textStyle
              .merge(TextStyle(fontWeight: FontWeight.bold));
          return Padding(
            padding: EdgeInsets.all(2.0),
            child: _parseChildNodes(context, nextContext, node.nodes),
          );
        case 'hr':
          return Divider(
              height: 3.0,
              thickness: 3.0,
              color: defaultTextStyle?.color ?? Colors.black);
        case 'details':
          final summaryRes = _parseChildNodesList(
              context, parseContext, node.nodes, {'summary'});
          final nodes = _parseChildNodes(context, nextContext, node.nodes,
              ignoreTags: {'summary'});
          return Details(
            child: nodes,
            summary: summaryRes.isEmpty ? null : summaryRes.first,
            color: defaultTextStyle?.color ?? Colors.black,
          );
      }
      return _parseChildNodes(context, nextContext, node.nodes);
    } else {
      return _parseChildNodes(context, parseContext, node.nodes);
    }
  }

  String _condenseHtmlWhitespace(String stringToTrim) {
    stringToTrim = stringToTrim.replaceAll('\n', ' ').replaceAll('\r', '');
    while (stringToTrim.contains('  ')) {
      stringToTrim = stringToTrim.replaceAll('  ', ' ');
    }
    return stringToTrim;
  }

  @override
  Widget build(BuildContext context) {
    String data = html;

    if (renderNewlines) {
      data = data.replaceAll('\n', '<br />');
    }

    final parseContext = ParseContext(
      textStyle: defaultTextStyle,
      linkStyle: linkStyle,
    );
    final nodeParsed = _parseNode(context, parseContext, parser.parseFragment(data));
    final widget = inlineSpanEnd != null
      ? _addInlineSpanToNode(inlineSpan: _optimizeTextspan(inlineSpanEnd!), nodeParsed: nodeParsed)
      : nodeParsed;

    if (shrinkToFit) {
      return widget;
    }
    return Container(
      width: double.infinity,
      child: widget,
    );
  }

  Widget _addInlineSpanToNode({required InlineSpan inlineSpan, required Widget nodeParsed}) {
    if (nodeParsed is CleanRichText) {
      return _addInlineSpanToCleanRichText(inlineSpan: inlineSpan, richText: nodeParsed);
    } else if (nodeParsed is Column && nodeParsed.children.isNotEmpty) {
      return _addInlineSpanToColumn(inlineSpan: inlineSpan, column: nodeParsed);
    } else {
      return CleanRichText(
        TextSpan(
          children: [
            WidgetSpan(child: nodeParsed),
            inlineSpan
          ]
        ),
        maxLines: maxLines
      );
    }
  }

  Widget _addInlineSpanToCleanRichText({required InlineSpan inlineSpan, required CleanRichText richText}) {
    final childRichText = richText.child;
    if (childRichText is TextSpan) {
      return CleanRichText(
        TextSpan(
          children: [
            TextSpan(
                text: childRichText.text,
                style: childRichText.style,
                recognizer: childRichText.recognizer,
                mouseCursor: childRichText.mouseCursor,
                onEnter: childRichText.onEnter,
                onExit: childRichText.onExit,
                semanticsLabel: childRichText.semanticsLabel,
                locale: childRichText.locale,
                spellOut: childRichText.spellOut,
                children: [
                  if (childRichText.children != null) ...childRichText.children!,
                ]),
            inlineSpan
          ],
        ),
        maxLines: richText.maxLines,
        textAlign: richText.textAlign,
      );
    } else {
      return CleanRichText(
        TextSpan(
          children: [
            childRichText,
            inlineSpan
          ]
        ),
        maxLines: richText.maxLines,
        textAlign: richText.textAlign,
      );
    }
  }

  Widget _addInlineSpanToColumn({required InlineSpan inlineSpan, required Column column}) {
    final columnChildren = column.children;
    final lastChild = columnChildren.removeLast();
    Widget newLastChild;
    if (lastChild is CleanRichText) {
      newLastChild = _addInlineSpanToCleanRichText(inlineSpan: inlineSpan, richText: lastChild);
    } else {
      newLastChild = CleanRichText(
        TextSpan(
          children: [
            WidgetSpan(child: lastChild),
            inlineSpan
          ]
        ),
        maxLines: maxLines
      );
    }
    return Column(
      crossAxisAlignment: column.crossAxisAlignment,
      mainAxisAlignment: column.mainAxisAlignment,
      mainAxisSize: column.mainAxisSize,
      textDirection: column.textDirection,
      textBaseline: column.textBaseline,
      verticalDirection: column.verticalDirection,
      children: [
        ...columnChildren,
        newLastChild
      ]
    );
  }
}

class ParseContext {
  TextStyle textStyle;
  TextStyle linkStyle;
  bool condenseWhitespace = true;
  bool insideAnchor = false;
  int listDepth = 0;

  ParseContext({
    TextStyle? textStyle,
    TextStyle? linkStyle,
    this.condenseWhitespace = true,
    this.insideAnchor = false,
    this.listDepth = 0,
  })  : this.textStyle = textStyle ?? TextStyle(),
        this.linkStyle = linkStyle ?? TextStyle();

  ParseContext.fromContext(ParseContext parseContext)
      : this.textStyle = parseContext.textStyle,
        this.linkStyle = parseContext.linkStyle,
        this.condenseWhitespace = parseContext.condenseWhitespace,
        this.insideAnchor = parseContext.insideAnchor,
        this.listDepth = parseContext.listDepth;
}

class _ParseTableResult {
  final List<List<Widget>> rows;
  final Widget? caption;
  _ParseTableResult({required this.rows, this.caption});
}

class _ParseRubyResult {
  final InlineSpan text;
  final InlineSpan base;
  _ParseRubyResult({required this.text, required this.base});
}
